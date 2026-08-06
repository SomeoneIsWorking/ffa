// The guest machine: the player's real ROM running on SameBoy's core.
//
// The port does not reimplement Final Fantasy Adventure's logic. It runs it, and reads the world out
// of it. This class is the boundary: it owns the emulated machine, and exposes exactly three things
// the rest of the port needs —
//
//   * run_frame()          advance one frame of real game logic
//   * wram() / peek()      read live world state (rooms, the 20 entity slots, the player)
//   * on_execute()         a symbol-keyed hook point where native C++ takes over a routine
//
// Nothing above this layer knows it is talking to an emulator, which is what lets routines migrate
// to native code one at a time without the renderer noticing.
#pragma once

#include <cstdint>
#include <filesystem>
#include <functional>
#include <memory>
#include <span>
#include <string>

struct GB_gameboy_s;

namespace ffa::gb {

inline constexpr int kScreenW = 160;
inline constexpr int kScreenH = 144;

enum class Button { kRight, kLeft, kUp, kDown, kA, kB, kSelect, kStart };

// FFA's base cartridge is DMG-only (no CGB flag), so DMG-B is the machine it was written for.
// The DX colour patch sets the CGB-only flag ($c0) and must run as a CGB or its palettes never
// get programmed.
enum class Model { kDmg, kCgb };

class Machine {
 public:
    explicit Machine(Model model = Model::kDmg);
    ~Machine();
    Machine(const Machine&) = delete;
    Machine& operator=(const Machine&) = delete;

    // The ROM is passed as bytes and never written to disk. Returns false with `error` filled.
    bool load(std::span<const std::uint8_t> rom, std::string& error);

    void reset();
    void run_frame();

    void set_button(Button b, bool pressed);

    // ── live state ──
    // Direct views into guest memory. Reading these has no side effects on the machine, which is
    // what makes them safe for the renderer to sample mid-frame.
    std::span<const std::uint8_t> wram() const;
    std::span<const std::uint8_t> vram() const;
    std::span<const std::uint8_t> oam() const;
    std::span<const std::uint8_t> hram() const;

    // CGB palette RAM: 8 palettes x 4 colours x 2 bytes, little-endian BGR555. Empty on a DMG.
    // This is what the DX patch actually programs, and reading it beats hunting for the tables in
    // a remapped 1 MiB image — the game computes the answer for us, per scene.
    std::span<const std::uint8_t> bg_palettes() const;
    std::span<const std::uint8_t> obj_palettes() const;
    Model model() const { return model_; }

    // Reads through the guest memory map. Prefer wram() for bulk state; use this for IO registers
    // and for addresses whose region you do not want to hard-code.
    std::uint8_t peek(std::uint16_t addr) const;
    std::uint16_t peek16(std::uint16_t addr) const;

    // ── the reference picture ──
    // SameBoy's own output, as RGBA8888. This is an INSTRUMENT (and a "classic mode" view): it is
    // how extracted data and the native state view get checked against a known-good reference. It is
    // not how the HD-2D game is drawn.
    std::span<const std::uint32_t> framebuffer() const;
    std::uint64_t frames() const { return frames_; }

    // ── persistence ──
    // The battery save is the cartridge's own SRAM (MBC2: 512 four-bit cells), i.e. an ordinary
    // .sav interchangeable with any emulator. Players expect their saves to travel, and it is also
    // how a test run reaches real gameplay without replaying the opening.
    bool load_battery(const std::filesystem::path& path, std::string& error);
    bool save_battery(const std::filesystem::path& path, std::string& error) const;
    bool has_battery() const;

    // Save states are SameBoy's own format: a whole-machine snapshot, used for fast iteration and as
    // regression fixtures. Unlike a .sav these are emulator-specific.
    bool save_state(const std::filesystem::path& path, std::string& error) const;
    bool load_state(const std::filesystem::path& path, std::string& error);

    // ── native overrides ──
    // Called before every instruction, with the guest PC. A hook that returns true has handled the
    // routine natively; the callee is responsible for leaving the machine in a consistent state.
    // The original body stays in the ROM and stays runnable, so any override can be A/B compared
    // against the code it replaces.
    using ExecuteHook = std::function<bool(std::uint16_t pc, std::uint8_t opcode)>;
    void on_execute(ExecuteHook hook);

    GB_gameboy_s* raw() { return gb_.get(); }

    // Called from SameBoy's C callback. Public because a C trampoline cannot be a friend, not
    // because anything above this layer should call it.
    void dispatch_execute(std::uint16_t pc, std::uint8_t opcode);

 private:
    // Wraps GB_get_direct_access; the int is a GB_direct_access_t, kept untyped so this header does
    // not have to drag SameBoy's headers into everything that renders.
    std::span<const std::uint8_t> direct(int access) const;

    struct Deleter {
        void operator()(GB_gameboy_s* gb) const;
    };
    std::unique_ptr<GB_gameboy_s, Deleter> gb_;
    std::unique_ptr<std::uint32_t[]> pixels_;
    ExecuteHook execute_hook_;
    std::uint64_t frames_ = 0;
    bool loaded_ = false;
    Model model_ = Model::kDmg;
};

}  // namespace ffa::gb
