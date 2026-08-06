#include "gb/machine.h"

#include <format>

extern "C" {
#include "Core/gb.h"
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
    GB_set_key_state(gb_.get(), to_gb_key(b), pressed);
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
    if (GB_load_state(gb_.get(), path.string().c_str()) != 0) {
        error = std::format("{} is not a save state for this ROM", path.string());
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
