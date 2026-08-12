#include "gb/machine.h"

#include <algorithm>
#include <format>
#include <string>
#include <string_view>

extern "C" {
#include "Core/gb.h"
#include "Core/memory.h"
}

#include "cgb_boot.h"
#include "dmg_boot.h"  // generated: SameBoy's MIT boot ROM, assembled from source at build time
#include "lucent/log.h"

namespace ffa::gb {
namespace {

GB_key_t to_gb_key(Button b) {
    switch (b) {
        case Button::kRight:  return GB_KEY_RIGHT;
        case Button::kLeft:   return GB_KEY_LEFT;
        case Button::kUp:     return GB_KEY_UP;
        case Button::kDown:   return GB_KEY_DOWN;
        case Button::kA:      return GB_KEY_A;
        case Button::kB:      return GB_KEY_B;
        case Button::kSelect: return GB_KEY_SELECT;
        default:              return GB_KEY_START;
    }
}

// SameBoy asks the frontend how to pack a colour. The port wants plain RGBA8888 so the picture can
// be handed straight to a texture or written to a PNG without a second conversion.
std::uint32_t rgb_encode(GB_gameboy_t*, std::uint8_t r, std::uint8_t g, std::uint8_t b) {
    return static_cast<std::uint32_t>(r) | static_cast<std::uint32_t>(g) << 8 |
           static_cast<std::uint32_t>(b) << 16 | 0xFF000000u;
}

Machine* owner_of(GB_gameboy_t* gb) {
    return static_cast<Machine*>(GB_get_user_data(gb));
}

void execute_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t opcode) {
    if (Machine* m = owner_of(gb)) m->dispatch_execute(addr, opcode);
}

bool write_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t data) {
    if (Machine* m = owner_of(gb)) m->dispatch_write(addr, data);
    return true;   // never prevent the write: this observes, it does not intervene
}

std::uint8_t read_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t data) {
    if (Machine* m = owner_of(gb)) return m->dispatch_read(addr, data);
    return data;
}

// SameBoy's own diagnostics. Without a callback the core writes them to stdout with no prefix,
// which is both outside lucent and easy to lose in a run's output — and one of those lines is the
// only place a failed save-state load is reported at all (see load_state).
std::string g_core_log;          // what the core said since the last clear
bool g_core_log_capture = false; // while true, hold the lines instead of only printing them

void log_callback(GB_gameboy_t*, const char* text, GB_log_attributes_t) {
    if (!text) return;
    std::string_view line(text);
    while (!line.empty() && (line.back() == '\n' || line.back() == '\r')) line.remove_suffix(1);
    if (line.empty()) return;
    if (g_core_log_capture) {
        if (!g_core_log.empty()) g_core_log += " / ";
        g_core_log += line;
    }
    lucent::debug("gb", "core: {}", line);
}

}  // namespace

void Machine::Deleter::operator()(GB_gameboy_s* gb) const {
    if (!gb) return;
    GB_free(gb);
    ::operator delete(gb);
}

Machine::Machine(Model model)
    : gb_(static_cast<GB_gameboy_s*>(::operator new(sizeof(GB_gameboy_t)))),
      pixels_(std::make_unique<std::uint32_t[]>(kScreenW * kScreenH)),
      model_(model) {
    auto* gb = gb_.get();
    // The base cartridge is DMG-only, so DMG-B is the machine it was written for and running it as
    // a CGB would change palettes and timing. The DX patch is CGB-only and needs the other.
    GB_init(gb, model == Model::kCgb ? GB_MODEL_CGB_E : GB_MODEL_DMG_B);
    GB_set_user_data(gb, this);
    GB_set_rgb_encode_callback(gb, rgb_encode);
    GB_set_log_callback(gb, log_callback);
    GB_set_pixels_output(gb, pixels_.get());

    // SameBoy's core polls an async input callback once per frame, and its DEFAULT implementation
    // reads a line from stdin and runs it as a debugger command. That is right for its own CLI
    // frontend and wrong for a game: it swallows stdin and can block on a terminal. The debugger
    // itself is left compiled in — it is useful for RE work — but nothing drives it from stdin.
    GB_set_async_input_callback(gb, nullptr);

    if (model == Model::kCgb) {
        GB_load_boot_rom_from_buffer(gb, kCgbBootRom.data(), kCgbBootRom.size());
    } else {
        GB_load_boot_rom_from_buffer(gb, kDmgBootRom.data(), kDmgBootRom.size());
    }
}

Machine::~Machine() = default;

bool Machine::load(std::span<const std::uint8_t> rom, std::string& error) {
    if (rom.empty()) {
        error = "no ROM data";
        return false;
    }
    auto* gb = gb_.get();
    GB_load_rom_from_buffer(gb, rom.data(), rom.size());
    GB_reset(gb);
    loaded_ = true;
    frames_ = 0;
    lucent::info("gb", "machine ready: {}, {} KiB ROM, SameBoy core",
                 model_ == Model::kCgb ? "CGB-E" : "DMG-B", rom.size() / 1024);
    return true;
}

void Machine::reset() {
    GB_reset(gb_.get());
    frames_ = 0;
}

void Machine::run_frame() {
    if (!loaded_) {
        lucent::error("gb", "run_frame() with no ROM loaded");
        return;
    }
    GB_run_frame(gb_.get());
    ++frames_;
}

void Machine::set_button(Button b, bool pressed) {
    const std::uint8_t bit = static_cast<std::uint8_t>(1u << static_cast<int>(b));
    if (pressed) buttons_ |= bit; else buttons_ &= static_cast<std::uint8_t>(~bit);
    GB_set_key_state(gb_.get(), to_gb_key(b), pressed);
}

std::uint16_t Machine::rom_bank() const {
    // Through the public accessor, not gb->mbc_rom_bank: the struct is opaque bytes without
    // GB_INTERNAL, and defining that to read one field would couple this port to SameBoy's
    // internals for no gain. GB_get_direct_access hands back the same number, already masked to
    // the image's bank count.
    std::uint16_t bank = 0;
    std::size_t size = 0;
    GB_get_direct_access(const_cast<GB_gameboy_s*>(gb_.get()), GB_DIRECT_ACCESS_ROM, &size, &bank);
    return bank;
}

void Machine::on_execute(ExecuteHook hook) {
    execute_hook_ = std::move(hook);
    auto* gb = gb_.get();
    // The callback costs a call per instruction, so it is only installed when something is actually
    // hooked. Clearing the last hook removes it again.
    GB_set_execution_callback(gb, execute_hook_ ? execute_callback : nullptr);
}

void Machine::dispatch_execute(std::uint16_t pc, std::uint8_t opcode) {
    if (execute_hook_) execute_hook_(pc, opcode);
}

void Machine::on_write(WriteHook hook) {
    write_hook_ = std::move(hook);
    auto* gb = gb_.get();
    // Same reasoning as the execution callback: a call per guest write is not free, so it is only
    // installed while something is watching.
    GB_set_write_memory_callback(gb, write_hook_ ? write_callback : nullptr);
}

void Machine::dispatch_write(std::uint16_t addr, std::uint8_t value) {
    if (write_hook_) write_hook_(addr, value);
}

Machine::Registers Machine::registers() const {
    const GB_registers_t* r = GB_get_registers(const_cast<GB_gameboy_t*>(gb_.get()));
    return Registers{r->af, r->bc, r->de, r->hl, r->sp, r->pc};
}

void Machine::set_registers(const Registers& v) {
    GB_registers_t* r = GB_get_registers(gb_.get());
    r->af = static_cast<std::uint16_t>(v.af & 0xFFF0);  // the low nibble of F does not exist
    r->bc = v.bc;
    r->de = v.de;
    r->hl = v.hl;
    r->sp = v.sp;
    r->pc = v.pc;
}

void Machine::poke(std::uint16_t addr, std::uint8_t value) {
    GB_write_memory(gb_.get(), addr, value);
}

bool Machine::call_guest(std::uint16_t addr, const Registers& in, int max_frames,
                         std::string& error) {
    // $0038 is rst 38, the classic "ran off into unmapped space" vector. The game never calls it
    // on purpose, so seeing the PC there means our own ret and nothing else. Picking an address
    // the guest DOES execute would make a normal call look like a return.
    constexpr std::uint16_t kSentinel = 0x0038;
    // Where the game was. Restored on return so its main loop carries on from the instruction it
    // was about to run, with only the routine's MEMORY side effects kept. Without this the CPU
    // would fall out of the sentinel and execute $0038 onwards as if it were code.
    const Registers before = registers();
    Registers r = in;
    r.pc = addr;
    r.sp = static_cast<std::uint16_t>(in.sp - 2);
    set_registers(r);
    poke(static_cast<std::uint16_t>(r.sp), static_cast<std::uint8_t>(kSentinel & 0xFF));
    poke(static_cast<std::uint16_t>(r.sp + 1), static_cast<std::uint8_t>(kSentinel >> 8));

    bool returned = false;
    ExecuteHook previous = execute_hook_;
    on_execute([&](std::uint16_t pc, std::uint8_t) {
        if (pc == kSentinel) returned = true;
        return false;
    });
    int frames = 0;
    for (; frames < max_frames && !returned; ++frames) run_frame();
    on_execute(previous);

    if (returned) set_registers(before);

    if (!returned) {
        error = std::format(
            "guest call to ${:04x} did not return within {} frame(s): the PC never reached the "
            "${:04x} sentinel. The machine is now in an UNDEFINED state — do not read room data "
            "from it",
            addr, max_frames, kSentinel);
        return false;
    }
    lucent::debug("gb", "guest call ${:04x} returned after {} frame(s); registers restored to "
                  "pc=${:04x} sp=${:04x}", addr, frames, before.pc, before.sp);
    return true;
}

bool Machine::call_guest_stepped(std::uint16_t addr, const Registers& in, std::string& error) {
    constexpr std::uint16_t kSentinel = 0x0038;

    // Step with interrupts still on until the PC actually moves: that proves the CPU is running
    // rather than halted, and only a running CPU can be taken over.
    {
        const std::uint16_t pc0 = registers().pc;
        int spins = 0;
        constexpr int kMaxSpins = 200000;
        for (; spins < kMaxSpins && registers().pc == pc0; ++spins) GB_run(gb_.get());
        if (spins >= kMaxSpins) {
            error = std::format("the CPU never executed an instruction in {} steps (pc pinned at "
                                "${:04x}): wedged, not merely halted", kMaxSpins, pc0);
            return false;
        }
    }

    const std::uint8_t saved_ie = peek(0xFFFF);
    poke(0xFFFF, 0x00);
    const Registers before = registers();

    Registers r = in;
    r.pc = addr;
    r.sp = static_cast<std::uint16_t>(in.sp - 2);
    set_registers(r);
    poke(static_cast<std::uint16_t>(r.sp), static_cast<std::uint8_t>(kSentinel & 0xFF));
    poke(static_cast<std::uint16_t>(r.sp + 1), static_cast<std::uint8_t>(kSentinel >> 8));

    constexpr long kBudget = 2000000;
    long steps = 0;
    bool returned = false;
    for (; steps < kBudget; ++steps) {
        if (registers().pc == kSentinel) { returned = true; break; }
        GB_run(gb_.get());
    }
    const std::uint16_t stuck_at = registers().pc;
    const std::uint16_t stuck_bank = rom_bank();

    poke(0xFFFF, saved_ie);
    set_registers(before);

    if (!returned) {
        error = std::format("guest call to ${:04x} did not reach the ${:04x} sentinel in {} "
                            "instruction(s); the PC was ${:04x} in bank {}",
                            addr, kSentinel, steps, stuck_at, stuck_bank);
        return false;
    }
    lucent::debug("gb", "stepped guest call ${:04x} returned after {} instruction(s)", addr, steps);
    return true;
}

void Machine::set_ret_stubs(std::span<const std::uint16_t> addresses) {
    ret_stubs_.assign(addresses.begin(), addresses.end());
    std::sort(ret_stubs_.begin(), ret_stubs_.end());
    ret_stubs_.erase(std::unique(ret_stubs_.begin(), ret_stubs_.end()), ret_stubs_.end());
    stub_fetches_ = 0;
    stub_data_reads_ = 0;
    // The callback costs a branch on every memory read, so it is only installed while something is
    // stubbed, and removing the last stub removes it again.
    GB_set_read_memory_callback(gb_.get(), ret_stubs_.empty() ? nullptr : read_callback);
    for (const std::uint16_t a : ret_stubs_)
        lucent::info("gb", "ret stub at ${:04x}: the fetch there now reads $c9", a);
}

std::uint8_t Machine::dispatch_read(std::uint16_t addr, std::uint8_t data) {
    if (ret_stubs_.empty()) return data;
    if (!std::binary_search(ret_stubs_.begin(), ret_stubs_.end(), addr)) return data;
    // An opcode fetch has already stepped the program counter past the byte it is reading; a data
    // read of the same address has not. Without this test a table that happens to live at a stubbed
    // address would start reading $c9, which is a corruption no log would mention.
    const GB_registers_t* r = GB_get_registers(gb_.get());
    if (r->pc != static_cast<std::uint16_t>(addr + 1)) {
        ++stub_data_reads_;
        return data;
    }
    ++stub_fetches_;
    return 0xC9;  // ret
}

void Machine::stub_report() const {
    if (ret_stubs_.empty()) {
        lucent::info("gb", "ret stubs: none installed");
        return;
    }
    lucent::info("gb",
                 "ret stubs: {} address(es), {} fetch(es) answered with $c9, {} read(s) of those "
                 "addresses left alone because they were data, not instructions",
                 ret_stubs_.size(), stub_fetches_, stub_data_reads_);
    if (stub_fetches_ == 0)
        lucent::warn("gb",
                     "  NO stub ever fired: nothing was overridden this run, whatever the mode "
                     "says. The routine was never called, or the address is wrong.");
}

// ── persistence ──

bool Machine::load_battery(const std::filesystem::path& path, std::string& error) {
    if (!std::filesystem::exists(path)) {
        error = std::format("no save file at {}", path.string());
        return false;
    }
    if (GB_load_battery(gb_.get(), path.string().c_str()) != 0) {
        error = std::format("{} is not a save this cartridge can load", path.string());
        return false;
    }
    lucent::info("gb", "loaded battery save {} ({} bytes)", path.filename().string(),
                 std::filesystem::file_size(path));
    return true;
}

bool Machine::save_battery(const std::filesystem::path& path, std::string& error) const {
    auto* gb = const_cast<GB_gameboy_s*>(gb_.get());
    if (GB_save_battery_size(gb) <= 0) {
        error = "this cartridge has no battery-backed save RAM";
        return false;
    }
    if (path.has_parent_path()) {
        std::error_code ec;
        std::filesystem::create_directories(path.parent_path(), ec);
    }
    if (GB_save_battery(gb, path.string().c_str()) != 0) {
        error = std::format("could not write {}", path.string());
        return false;
    }
    return true;
}

bool Machine::has_battery() const {
    return GB_save_battery_size(const_cast<GB_gameboy_s*>(gb_.get())) > 0;
}

bool Machine::save_state(const std::filesystem::path& path, std::string& error) const {
    if (path.has_parent_path()) {
        std::error_code ec;
        std::filesystem::create_directories(path.parent_path(), ec);
    }
    if (GB_save_state(const_cast<GB_gameboy_s*>(gb_.get()), path.string().c_str()) != 0) {
        error = std::format("could not write save state {}", path.string());
        return false;
    }
    return true;
}

bool Machine::load_state(const std::filesystem::path& path, std::string& error) {
    if (!std::filesystem::exists(path)) {
        error = std::format("no save state at {}", path.string());
        return false;
    }
    // GB_LOAD_STATE RETURNS 0 ON A REFUSED LOAD. save_state.c:1317 rejects a state whose Game Boy
    // model, version, VRAM size or MBC RAM size does not match, logs why, and then does
    // `return errno` — errno being 0, because nothing made a syscall fail. The machine is left
    // half-written and the frontend is told everything is fine.
    //
    // This was not theory: a DMG state loaded into the CGB build reported "loaded save state", ran
    // 13000 frames on a machine whose wMapNumber was $da, and the only clue was one unprefixed
    // line on stdout. So the core's own log for the duration of the load IS the return value here.
    g_core_log.clear();
    g_core_log_capture = true;
    const int rc = GB_load_state(gb_.get(), path.string().c_str());
    g_core_log_capture = false;
    if (rc != 0) {
        error = std::format("{} is not a save state for this ROM", path.string());
        return false;
    }
    if (!g_core_log.empty()) {
        error = std::format("{} was REFUSED by the core, which returned success anyway: {}",
                            path.string(), g_core_log);
        return false;
    }
    lucent::info("gb", "loaded save state {}", path.filename().string());
    return true;
}

// ── memory views ────────────────────────────────────────────────────────────────────────────────

std::span<const std::uint8_t> Machine::direct(int access) const {
    auto* gb = const_cast<GB_gameboy_s*>(gb_.get());
    std::size_t size = 0;
    auto* p = static_cast<const std::uint8_t*>(
        GB_get_direct_access(gb, static_cast<GB_direct_access_t>(access), &size, nullptr));
    if (!p || size == 0) return {};
    return {p, size};
}

std::span<const std::uint8_t> Machine::wram() const { return direct(GB_DIRECT_ACCESS_RAM); }
std::span<const std::uint8_t> Machine::vram() const { return direct(GB_DIRECT_ACCESS_VRAM); }
std::span<const std::uint8_t> Machine::oam() const { return direct(GB_DIRECT_ACCESS_OAM); }
std::span<const std::uint8_t> Machine::hram() const { return direct(GB_DIRECT_ACCESS_HRAM); }

std::span<const std::uint8_t> Machine::bg_palettes() const { return direct(GB_DIRECT_ACCESS_BGP); }
std::span<const std::uint8_t> Machine::obj_palettes() const { return direct(GB_DIRECT_ACCESS_OBP); }

std::uint8_t Machine::peek(std::uint16_t addr) const {
    auto* gb = const_cast<GB_gameboy_s*>(gb_.get());
    return GB_safe_read_memory(gb, addr);
}

std::uint16_t Machine::peek16(std::uint16_t addr) const {
    return static_cast<std::uint16_t>(peek(addr) | peek(static_cast<std::uint16_t>(addr + 1)) << 8);
}

std::span<const std::uint32_t> Machine::framebuffer() const {
    return {pixels_.get(), static_cast<std::size_t>(kScreenW) * kScreenH};
}

}  // namespace ffa::gb
