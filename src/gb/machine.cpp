#include "gb/machine.h"

#include <algorithm>
#include <format>
#include <fstream>
#include <string>
#include <string_view>

extern "C" {
#include "Core/gb.h"
#include "Core/memory.h"
#include "Core/random.h"
#include "Core/save_state.h"
}

#include "cgb_boot.h"
#include "dmg_boot.h" // generated: SameBoy's MIT boot ROM, assembled from source at build time
#include "lucent/log.h"

namespace ffa::gb {
namespace {

GB_key_t to_gb_key(Button b) {
    switch (b) {
    case Button::kRight: return GB_KEY_RIGHT;
    case Button::kLeft: return GB_KEY_LEFT;
    case Button::kUp: return GB_KEY_UP;
    case Button::kDown: return GB_KEY_DOWN;
    case Button::kA: return GB_KEY_A;
    case Button::kB: return GB_KEY_B;
    case Button::kSelect: return GB_KEY_SELECT;
    default: return GB_KEY_START;
    }
}

// SameBoy asks the frontend how to pack a colour. The port wants plain RGBA8888 so the picture can
// be handed straight to a texture or written to a PNG without a second conversion.
std::uint32_t rgb_encode(GB_gameboy_t*, std::uint8_t r, std::uint8_t g, std::uint8_t b) {
    return static_cast<std::uint32_t>(r) | static_cast<std::uint32_t>(g) << 8 | static_cast<std::uint32_t>(b) << 16 |
           0xFF000000u;
}

Machine* owner_of(GB_gameboy_t* gb) { return static_cast<Machine*>(GB_get_user_data(gb)); }

void execute_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t opcode) {
    if (Machine* m = owner_of(gb)) m->dispatch_execute(addr, opcode);
}

bool write_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t data) {
    if (Machine* m = owner_of(gb)) m->dispatch_write(addr, data);
    return true; // never prevent the write: this observes, it does not intervene
}

std::uint8_t read_callback(GB_gameboy_t* gb, std::uint16_t addr, std::uint8_t data) {
    if (Machine* m = owner_of(gb)) return m->dispatch_read(addr, data);
    return data;
}

void lcd_line_callback(GB_gameboy_t* gb, std::uint8_t line) {
    if (Machine* m = owner_of(gb)) m->dispatch_lcd_line(line);
}

// SameBoy's own diagnostics. Without a callback the core writes them to stdout with no prefix,
// which is both outside lucent and easy to lose in a run's output — and one of those lines is the
// only place a failed save-state load is reported at all (see load_state).
std::string g_core_log;          // what the core said since the last clear
bool g_core_log_capture = false; // while true, hold the lines instead of only printing them

// THE POWER-ON RAM PATTERN IS PINNED, and machine.h says why at length. One line here.
constexpr std::uint64_t kPowerOnRamSeed = 0x00FF00FF00FF00FFull;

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

} // namespace

void Machine::Deleter::operator()(GB_gameboy_s* gb) const {
    if (!gb) return;
    GB_free(gb);
    ::operator delete(gb);
}

Machine::Machine(Model model)
    : gb_(static_cast<GB_gameboy_s*>(::operator new(sizeof(GB_gameboy_t)))),
      pixels_(std::make_unique<std::uint32_t[]>(kScreenW * kScreenH)), model_(model) {
    execute_watch_heads_.fill(-1);
    // Before GB_init, because GB_init -> GB_reset -> reset_ram is what draws from the generator.
    GB_random_seed(kPowerOnRamSeed);
    auto* gb = gb_.get();
    // The base cartridge is DMG-only, so DMG-B is the machine it was written for and running it as
    // a CGB would change palettes and timing. The DX patch is CGB-only and needs the other.
    GB_init(gb, model == Model::kCgb ? GB_MODEL_CGB_E : GB_MODEL_DMG_B);
    GB_set_user_data(gb, this);
    GB_set_rgb_encode_callback(gb, rgb_encode);
    GB_set_log_callback(gb, log_callback);
    GB_set_pixels_output(gb, pixels_.get());
    GB_set_lcd_line_callback(gb, lcd_line_callback);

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
    if (running_) {
        error = "cannot load a ROM while the guest machine is running";
        return false;
    }
    if (rom.empty()) {
        error = "no ROM data";
        return false;
    }
    auto* gb = gb_.get();
    GB_load_rom_from_buffer(gb, rom.data(), rom.size());
    GB_reset(gb);
    loaded_       = true;
    rom_identity_ = std::make_shared<const int>(0);
    frames_       = 0;
    ppu_lines_.clear();
    buttons_ = 0;
    apply_buttons_to_core(buttons_);
    lucent::info("gb", "machine ready: {}, {} KiB ROM, SameBoy core", model_ == Model::kCgb ? "CGB-E" : "DMG-B",
                 rom.size() / 1024);
    return true;
}

void Machine::reset() {
    if (running_) {
        lucent::error("gb", "reset() cannot re-enter a running guest machine");
        return;
    }
    GB_reset(gb_.get());
    apply_buttons_to_core(buttons_);
    frames_ = 0;
    ppu_lines_.clear();
}

void Machine::run_frame() {
    if (!loaded_) {
        lucent::error("gb", "run_frame() with no ROM loaded");
        return;
    }
    if (running_) {
        lucent::error("gb", "run_frame() cannot re-enter a running guest machine");
        return;
    }
    running_ = true;
    if (ppu_capture_enabled_) ppu_lines_.clear();
    GB_run_frame(gb_.get());
    running_ = false;
    ++frames_;
}

void Machine::set_button(Button b, bool pressed) {
    const std::uint8_t bit = static_cast<std::uint8_t>(1u << static_cast<int>(b));
    if (pressed) buttons_ |= bit;
    else buttons_ &= static_cast<std::uint8_t>(~bit);
    GB_set_key_state(gb_.get(), to_gb_key(b), pressed);
}

std::uint16_t Machine::rom_bank() const {
    // Through the public accessor, not gb->mbc_rom_bank: the struct is opaque bytes without
    // GB_INTERNAL, and defining that to read one field would couple this port to SameBoy's
    // internals for no gain. GB_get_direct_access hands back the same number, already masked to
    // the image's bank count.
    std::uint16_t bank = 0;
    std::size_t size   = 0;
    GB_get_direct_access(const_cast<GB_gameboy_s*>(gb_.get()), GB_DIRECT_ACCESS_ROM, &size, &bank);
    return bank;
}

void Machine::on_execute(ExecuteHook hook) {
    execute_hook_ = std::move(hook);
    auto* gb      = gb_.get();
    // The callback costs a call per instruction, so it is only installed when something is actually
    // hooked. Clearing the last hook removes it again.
    GB_set_execution_callback(gb, (execute_hook_ || !execute_watches_.empty()) ? execute_callback : nullptr);
}

void Machine::watch_execute(std::uint16_t address, ExecuteWatch watch) {
    const int index = static_cast<int>(execute_watches_.size());
    execute_watches_.push_back({execute_watch_heads_[address], std::move(watch)});
    execute_watch_heads_[address] = index;
    GB_set_execution_callback(gb_.get(), execute_callback);
}

void Machine::dispatch_execute(std::uint16_t pc, std::uint8_t opcode) {
    if (execute_hook_) execute_hook_(pc, opcode);
    for (int index = execute_watch_heads_[pc]; index >= 0; index = execute_watches_[index].next)
        execute_watches_[index].watch();
}

void Machine::on_write(WriteHook hook) {
    write_hook_ = std::move(hook);
    auto* gb    = gb_.get();
    // Same reasoning as the execution callback: a call per guest write is not free, so it is only
    // installed while something is watching.
    GB_set_write_memory_callback(gb, write_hook_ ? write_callback : nullptr);
}

void Machine::dispatch_write(std::uint16_t addr, std::uint8_t value) {
    if (write_hook_) write_hook_(addr, value);
}

void Machine::enable_ppu_capture(bool enabled) {
    ppu_capture_enabled_ = enabled;
    ppu_lines_.clear();
}

void Machine::dispatch_lcd_line(std::uint8_t line) {
    if (!ppu_capture_enabled_) return;
    PpuLineState state;
    state.line         = line;
    const auto io      = direct(GB_DIRECT_ACCESS_IO);
    const auto read_io = [&io](std::uint8_t reg) { return reg < io.size() ? io[reg] : static_cast<std::uint8_t>(0); };
    state.lcdc         = read_io(GB_IO_LCDC);
    state.stat         = read_io(GB_IO_STAT);
    state.scx          = read_io(GB_IO_SCX);
    state.scy          = read_io(GB_IO_SCY);
    state.ly           = line;
    state.wx           = read_io(GB_IO_WX);
    state.wy           = read_io(GB_IO_WY);
    state.bgp          = read_io(GB_IO_BGP);
    state.obp0         = read_io(GB_IO_OBP0);
    state.obp1         = read_io(GB_IO_OBP1);
    const auto copy    = [this](int access, auto& destination) {
        const auto source = direct(access);
        const auto count  = std::min(source.size(), destination.size());
        std::copy_n(source.begin(), count, destination.begin());
    };
    copy(GB_DIRECT_ACCESS_VRAM, state.vram);
    copy(GB_DIRECT_ACCESS_OAM, state.oam);
    copy(GB_DIRECT_ACCESS_BGP, state.bg_palettes);
    copy(GB_DIRECT_ACCESS_OBP, state.obj_palettes);
    ppu_lines_.push_back(state);
}

bool Machine::write_ppu_capture(const std::filesystem::path& path, std::string& error) const {
    if (!ppu_capture_enabled_) {
        error = "PPU capture is disabled";
        return false;
    }
    if (ppu_lines_.empty()) {
        error = "PPU capture contains no scanlines";
        return false;
    }
    if (path.has_parent_path()) {
        std::error_code ec;
        std::filesystem::create_directories(path.parent_path(), ec);
        if (ec) {
            error = std::format("could not create {}: {}", path.parent_path().string(), ec.message());
            return false;
        }
    }
    std::ofstream out(path, std::ios::binary);
    if (!out) {
        error = std::format("could not open {}", path.string());
        return false;
    }
    constexpr std::array<char, 8> magic{'F', 'F', 'A', 'P', 'P', 'U', '1', '\0'};
    const auto write_u32 = [&out](std::uint32_t value) {
        const std::array<std::uint8_t, 4> bytes{static_cast<std::uint8_t>(value), static_cast<std::uint8_t>(value >> 8),
                                                static_cast<std::uint8_t>(value >> 16),
                                                static_cast<std::uint8_t>(value >> 24)};
        out.write(reinterpret_cast<const char*>(bytes.data()), bytes.size());
    };
    const auto write_u64 = [&out](std::uint64_t value) {
        for (int shift = 0; shift < 64; shift += 8) {
            const auto byte = static_cast<char>(value >> shift);
            out.write(&byte, 1);
        }
    };
    out.write(magic.data(), magic.size());
    write_u32(2);
    write_u32(static_cast<std::uint32_t>(ppu_lines_.size()));
    write_u64(frames_);
    for (const PpuLineState& state : ppu_lines_) {
        const std::array<std::uint8_t, 11> registers{state.line, state.lcdc, state.stat, state.scx,
                                                     state.scy,  state.ly,   state.wx,   state.wy,
                                                     state.bgp,  state.obp0, state.obp1};
        out.write(reinterpret_cast<const char*>(registers.data()), registers.size());
        out.write(reinterpret_cast<const char*>(state.vram.data()), state.vram.size());
        out.write(reinterpret_cast<const char*>(state.oam.data()), state.oam.size());
        out.write(reinterpret_cast<const char*>(state.bg_palettes.data()), state.bg_palettes.size());
        out.write(reinterpret_cast<const char*>(state.obj_palettes.data()), state.obj_palettes.size());
    }
    if (!out) {
        error = std::format("could not write {}", path.string());
        return false;
    }
    error.clear();
    return true;
}

Machine::Registers Machine::registers() const {
    const GB_registers_t* r = GB_get_registers(const_cast<GB_gameboy_t*>(gb_.get()));
    return Registers{r->af, r->bc, r->de, r->hl, r->sp, r->pc};
}

void Machine::set_registers(const Registers& v) {
    GB_registers_t* r = GB_get_registers(gb_.get());
    r->af             = static_cast<std::uint16_t>(v.af & 0xFFF0); // the low nibble of F does not exist
    r->bc             = v.bc;
    r->de             = v.de;
    r->hl             = v.hl;
    r->sp             = v.sp;
    r->pc             = v.pc;
}

void Machine::poke(std::uint16_t addr, std::uint8_t value) { GB_write_memory(gb_.get(), addr, value); }

bool Machine::call_guest(std::uint16_t addr, const Registers& in, int max_frames, std::string& error) {
    // $0038 is rst 38, the classic "ran off into unmapped space" vector. The game never calls it
    // on purpose, so seeing the PC there means our own ret and nothing else. Picking an address
    // the guest DOES execute would make a normal call look like a return.
    constexpr std::uint16_t kSentinel = 0x0038;
    // Where the game was. Restored on return so its main loop carries on from the instruction it
    // was about to run, with only the routine's MEMORY side effects kept. Without this the CPU
    // would fall out of the sentinel and execute $0038 onwards as if it were code.
    const Registers before = registers();
    Registers r            = in;
    r.pc                   = addr;
    r.sp                   = static_cast<std::uint16_t>(in.sp - 2);
    set_registers(r);
    poke(static_cast<std::uint16_t>(r.sp), static_cast<std::uint8_t>(kSentinel & 0xFF));
    poke(static_cast<std::uint16_t>(r.sp + 1), static_cast<std::uint8_t>(kSentinel >> 8));

    bool returned        = false;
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
        error = std::format("guest call to ${:04x} did not return within {} frame(s): the PC never reached the "
                            "${:04x} sentinel. The machine is now in an UNDEFINED state — do not read room data "
                            "from it",
                            addr, max_frames, kSentinel);
        return false;
    }
    lucent::debug("gb",
                  "guest call ${:04x} returned after {} frame(s); registers restored to "
                  "pc=${:04x} sp=${:04x}",
                  addr, frames, before.pc, before.sp);
    return true;
}

bool Machine::invoke_guest(std::uint16_t addr, const Registers& in, std::uint64_t max_steps, Registers& out,
                           std::string& error) {
    constexpr std::uint16_t kSentinel = 0x0038;
    if (!loaded_) {
        error = "cannot invoke guest code before a ROM is loaded";
        return false;
    }
    if (running_) {
        error = "cannot invoke guest code while the machine is already running";
        return false;
    }
    if (max_steps == 0) {
        error = "guest invocation CPU-step budget must be positive";
        return false;
    }
    if (in.sp < 2) {
        error = std::format("guest invocation stack ${:04x} cannot hold the return sentinel", in.sp);
        return false;
    }

    const Registers before        = registers();
    Registers call                = in;
    call.pc                       = addr;
    call.sp                       = static_cast<std::uint16_t>(in.sp - 2);
    const std::uint8_t stack_low  = peek(call.sp);
    const std::uint8_t stack_high = peek(static_cast<std::uint16_t>(call.sp + 1));
    set_registers(call);
    poke(call.sp, static_cast<std::uint8_t>(kSentinel & 0xFF));
    poke(static_cast<std::uint16_t>(call.sp + 1), static_cast<std::uint8_t>(kSentinel >> 8));

    std::uint64_t steps = 0;
    for (; steps < max_steps; ++steps) {
        if (registers().pc == kSentinel) {
            out = registers();
            poke(call.sp, stack_low);
            poke(static_cast<std::uint16_t>(call.sp + 1), stack_high);
            set_registers(before);
            error.clear();
            lucent::debug("gb", "guest call ${:04x} returned after {} CPU step(s)", addr, steps);
            return true;
        }
        running_ = true;
        GB_run(gb_.get());
        running_ = false;
    }

    const Registers stopped = registers();
    error = std::format("guest call to ${:04x} did not return within {} CPU step(s); stopped at bank "
                        "${:02x}:${:04x} sp=${:04x}. The machine is now in an UNDEFINED state and must be "
                        "restored from a checkpoint",
                        addr, max_steps, rom_bank(), stopped.pc, stopped.sp);
    return false;
}

void Machine::set_ret_stubs(std::span<const std::uint16_t> addresses) {
    ret_stubs_.assign(addresses.begin(), addresses.end());
    std::sort(ret_stubs_.begin(), ret_stubs_.end());
    ret_stubs_.erase(std::unique(ret_stubs_.begin(), ret_stubs_.end()), ret_stubs_.end());
    stub_fetches_    = 0;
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
    return 0xC9; // ret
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
        lucent::warn("gb", "  NO stub ever fired: nothing was overridden this run, whatever the mode "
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
    lucent::info("gb", "loaded battery save {} ({} bytes)", path.filename().string(), std::filesystem::file_size(path));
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

bool Machine::has_battery() const { return GB_save_battery_size(const_cast<GB_gameboy_s*>(gb_.get())) > 0; }

bool Machine::save_state(const std::filesystem::path& path, std::string& error) const {
    if (running_) {
        error = "cannot save state while the guest machine is running";
        return false;
    }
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
    if (running_) {
        error = "cannot load state while the guest machine is running";
        return false;
    }
    std::ifstream in(path, std::ios::binary);
    const std::vector<std::uint8_t> state((std::istreambuf_iterator<char>(in)), std::istreambuf_iterator<char>());
    if (state.empty()) {
        error = std::format("{} is empty or unreadable", path.string());
        return false;
    }
    if (!load_core_state_transactionally(state, buttons_, error)) {
        error = std::format("{} was REFUSED: {}", path.string(), error);
        return false;
    }
    lucent::info("gb", "loaded save state {}", path.filename().string());
    return true;
}

bool Machine::capture_checkpoint(GuestCheckpoint& checkpoint, std::string& error) const {
    checkpoint = {};
    if (!loaded_ || !rom_identity_) {
        error = "cannot capture a machine checkpoint before a ROM is loaded";
        return false;
    }
    if (running_) {
        error = "cannot capture a guest checkpoint while the machine is running";
        return false;
    }
    auto* gb               = const_cast<GB_gameboy_s*>(gb_.get());
    const std::size_t size = GB_get_save_state_size(gb);
    if (size == 0) {
        error = "SameBoy reported a zero-byte checkpoint";
        return false;
    }
    checkpoint.core_.resize(size);
    GB_save_state_to_buffer(gb, checkpoint.core_.data());
    checkpoint.frames_       = frames_;
    checkpoint.buttons_      = buttons_;
    checkpoint.rom_identity_ = rom_identity_;
    error.clear();
    return true;
}

bool Machine::restore_checkpoint(const GuestCheckpoint& checkpoint, std::string& error) {
    if (!loaded_ || !rom_identity_) {
        error = "cannot restore a machine checkpoint before a ROM is loaded";
        return false;
    }
    if (running_) {
        error = "cannot restore a guest checkpoint while the machine is running";
        return false;
    }
    if (checkpoint.core_.empty()) {
        error = "cannot restore an empty machine checkpoint";
        return false;
    }
    if (checkpoint.rom_identity_ != rom_identity_) {
        error = "guest checkpoint belongs to another machine or an earlier ROM load";
        return false;
    }
    const std::size_t expected_size = GB_get_save_state_size(gb_.get());
    if (checkpoint.core_.size() != expected_size) {
        error = std::format("guest checkpoint has {} bytes; this machine requires {}", checkpoint.core_.size(),
                            expected_size);
        return false;
    }

    // SameBoy deliberately excludes frontend key state from save states. Apply the saved mask
    // before loading the core payload, so the payload then restores JOYP/IF and cannot observe a
    // synthetic key edge produced after the restore point.
    if (!load_core_state_transactionally(checkpoint.core_, checkpoint.buttons_, error)) return false;

    frames_  = checkpoint.frames_;
    buttons_ = checkpoint.buttons_;
    error.clear();
    return true;
}

bool Machine::load_core_state(std::span<const std::uint8_t> state, std::string& error) {
    // SameBoy can log a compatibility refusal and still return zero because its internal errno is
    // zero. The captured diagnostic is therefore part of the result, not optional logging.
    g_core_log.clear();
    g_core_log_capture = true;
    const int rc       = GB_load_state_from_buffer(gb_.get(), state.data(), state.size());
    g_core_log_capture = false;
    if (rc != 0) {
        error = "state is not compatible with this ROM";
        return false;
    }
    if (!g_core_log.empty()) {
        error = std::format("core returned success after refusing the state: {}", g_core_log);
        return false;
    }
    error.clear();
    return true;
}

bool Machine::load_core_state_transactionally(std::span<const std::uint8_t> state, std::uint8_t target_buttons,
                                              std::string& error) {
    const std::size_t rollback_size = GB_get_save_state_size(gb_.get());
    if (rollback_size == 0) {
        error = "SameBoy reported a zero-byte rollback state";
        return false;
    }
    std::vector<std::uint8_t> rollback(rollback_size);
    GB_save_state_to_buffer(gb_.get(), rollback.data());
    const std::uint8_t rollback_buttons = buttons_;

    apply_buttons_to_core(target_buttons);
    std::string target_error;
    if (load_core_state(state, target_error)) {
        error.clear();
        return true;
    }

    apply_buttons_to_core(rollback_buttons);
    std::string rollback_error;
    if (!load_core_state(rollback, rollback_error)) {
        loaded_ = false;
        rom_identity_.reset();
        error = std::format("state restore failed ({}) and rollback also failed ({}); machine is unusable",
                            target_error, rollback_error);
        return false;
    }
    error = target_error;
    return false;
}

void Machine::apply_buttons_to_core(std::uint8_t buttons) {
    for (int index = 0; index < 8; ++index) {
        const auto button = static_cast<Button>(index);
        GB_set_key_state(gb_.get(), to_gb_key(button), (buttons & static_cast<std::uint8_t>(1u << index)) != 0);
    }
}

// ── memory views ────────────────────────────────────────────────────────────────────────────────

std::span<const std::uint8_t> Machine::direct(int access) const {
    auto* gb         = const_cast<GB_gameboy_s*>(gb_.get());
    std::size_t size = 0;
    auto* p          = static_cast<const std::uint8_t*>(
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

} // namespace ffa::gb
