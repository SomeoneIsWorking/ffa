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
// Nothing above this layer knows it is talking to an emulator, which is what lets native code take
// over without the renderer noticing.
#pragma once

#include <array>
#include <cstdint>
#include <filesystem>
#include <functional>
#include <memory>
#include <span>
#include <string>
#include <vector>

struct GB_gameboy_s;

namespace ffa::gb {

inline constexpr int kScreenW = 160;
inline constexpr int kScreenH = 144;

enum class Button : std::uint8_t { kRight, kLeft, kUp, kDown, kA, kB, kSelect, kStart };

// FFA's base cartridge is DMG-only (no CGB flag), so DMG-B is the machine it was written for.
// The DX colour patch sets the CGB-only flag ($c0) and must run as a CGB or its palettes never
// get programmed.
enum class Model : std::uint8_t { kDmg, kCgb };

class Machine {
  public:
    explicit Machine(Model model = Model::kDmg);
    ~Machine();
    Machine(const Machine&)            = delete;
    Machine& operator=(const Machine&) = delete;

    // The ROM is passed as bytes and never written to disk. Returns false with `error` filled.
    bool load(std::span<const std::uint8_t> rom, std::string& error);

    // ── THE POWER-ON RAM PATTERN IS PINNED, and this is why ────────────────────────────────────
    //
    // SameBoy fills a DMG's work RAM with pseudo-random bytes at reset (Core/gb.c, reset_ram), and
    // its generator is seeded from time(NULL) in a library constructor (Core/random.c, init_seed).
    // Real hardware does leave RAM arbitrary, so that is faithful — but it made "the same replay"
    // produce a different guest every run, and this port's whole evidence story rests on a replay
    // being reproducible. It was not, and it was measurable rather than theoretical: six runs of
    // tests/fixtures/ingame.log to frame 60 landed on two different MAPS ($08 and $25) in two
    // different rooms, and three runs reported 18, 19 and 19 object slots "in use" with every byte
    // of every slot different (issue #39).
    //
    // Nothing the game reads after startup depends on the pattern — its own initObjects (bank00:
    // $0bd1) overwrites the whole object table — so pinning it costs no fidelity, and it is what
    // makes every measurement in this tree reproducible. A FIXED seed rather than a disabled
    // generator: GB_random_set_enabled(false) returns 0, which is a pattern too, a specific one, and
    // not the one the recorded fixtures were played against.

    void reset();
    void run_frame();

    void set_button(Button b, bool pressed);

    // The pad as it stands, one bit per Button in the same order app::InputLog uses. Mirrored here
    // because SameBoy owns the real state and offers no getter, and because a headless run driven
    // by --explore has no other way to write a replayable log of what it pressed.
    std::uint8_t buttons() const { return buttons_; }

    // Which ROM bank is mapped at $4000-$7FFF right now. A 16-bit PC in that window is not an
    // address in a 1 MiB image — the DX patch has 64 candidate banks for the same PC — so every
    // trace and watch line that reports a PC there has to report this beside it or it names
    // nothing findable.
    std::uint16_t rom_bank() const;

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

    // Optional PPU timing instrument. SameBoy calls the line hook at the start of each visible
    // and VBlank scanline; a record snapshots the registers and backing memories before that line
    // is rendered, so a transition frame is reconstructible rather than inferred from its tail.
    struct PpuLineState {
        std::uint8_t line = 0;
        std::uint8_t lcdc = 0;
        std::uint8_t stat = 0;
        std::uint8_t scx  = 0;
        std::uint8_t scy  = 0;
        std::uint8_t ly   = 0;
        std::uint8_t wx   = 0;
        std::uint8_t wy   = 0;
        std::uint8_t bgp  = 0;
        std::uint8_t obp0 = 0;
        std::uint8_t obp1 = 0;
        std::array<std::uint8_t, 8192> vram{};
        std::array<std::uint8_t, 160> oam{};
        std::array<std::uint8_t, 64> bg_palettes{};
        std::array<std::uint8_t, 64> obj_palettes{};
    };
    void enable_ppu_capture(bool enabled);
    bool ppu_capture_enabled() const { return ppu_capture_enabled_; }
    std::span<const PpuLineState> ppu_lines() const { return ppu_lines_; }
    bool write_ppu_capture(const std::filesystem::path& path, std::string& error) const;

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

    // An in-memory logical guest checkpoint for differential tests. The SameBoy payload is kept
    // opaque so callers cannot manufacture a plausible but incompatible state; the host-side frame
    // and button mirrors travel with it because restoring only the core would leave Machine lying
    // about the state it owns. The framebuffer is stale until the next rendered frame, and callback-
    // owned observer histories are deliberately not rewound; their installed hooks remain active.
    class GuestCheckpoint {
      public:
        bool empty() const { return core_.empty(); }
        std::size_t size() const { return core_.size(); }

      private:
        friend class Machine;
        std::vector<std::uint8_t> core_;
        std::uint64_t frames_ = 0;
        std::uint8_t buttons_ = 0;
        std::shared_ptr<const int> rom_identity_;
    };
    bool capture_checkpoint(GuestCheckpoint& checkpoint, std::string& error) const;
    bool restore_checkpoint(const GuestCheckpoint& checkpoint, std::string& error);

    // ── native overrides ──
    //
    // The SM83 register file, as the guest sees it. A copy, not a window: a native routine is
    // handed one, mutates it, and hands it back, so the machine is only ever changed at one point.
    // `f`'s low nibble is always zero on this CPU.
    struct Registers {
        std::uint16_t af = 0, bc = 0, de = 0, hl = 0, sp = 0, pc = 0;

        std::uint8_t a() const { return static_cast<std::uint8_t>(af >> 8); }
        std::uint8_t f() const { return static_cast<std::uint8_t>(af & 0xF0); }
        std::uint8_t b() const { return static_cast<std::uint8_t>(bc >> 8); }
        std::uint8_t c() const { return static_cast<std::uint8_t>(bc & 0xFF); }
        bool operator==(const Registers&) const = default;
    };
    Registers registers() const;
    void set_registers(const Registers& r);

    // Writes THROUGH the guest memory map, exactly as a guest `ld [addr], a` would — so an MBC
    // register write pages a bank and an IO write has its side effects. This is a debug facility
    // and nothing in the normal run may use it: the port's whole claim is that the ROM decides
    // what happens, and a poke is the port deciding instead.
    void poke(std::uint16_t addr, std::uint8_t value);

    // Calls a routine IN THE GUEST and returns when it rets. The return address pushed is
    // `sentinel`, an address the game never executes, so "it returned" is observed rather than
    // guessed at from a cycle count.
    //
    // WHY THIS IS NOT CHEATING. The alternative to driving the game's own room loader is
    // reimplementing it here, which would make the port's picture agree with the port's idea of
    // the ROM by construction — the exact circularity the extract gate exists to break. This runs
    // the ROM's code, on the ROM's data, and reads what the ROM produced.
    //
    // WHAT IT COSTS. The routine is entered from wherever the machine happened to be, so anything
    // the game's own main loop was mid-way through is abandoned; the machine is CONSISTENT for
    // reading room state and is NOT a machine you should keep playing. Interrupts still fire
    // during the call, which is deliberate — a routine that waits on VBlank has to be able to.
    //
    // Returns false and fills `error` if the sentinel is not reached inside `max_frames`, rather
    // than leaving a half-run routine and reporting success.
    bool call_guest(std::uint16_t addr, const Registers& in, int max_frames, std::string& error);

    // Invoke a guest routine one SameBoy CPU step at a time, capture its return registers, and stop
    // BEFORE the synthetic return sentinel executes. A running CPU step executes one instruction;
    // interrupt and HALT handling can consume a step without fetching one. This is the deterministic
    // fixture primitive: unlike call_guest(), it cannot run unrelated work to the end of a frame.
    // Routine memory effects are retained, while the synthetic return-address bytes and original
    // CPU registers are restored after a successful return. A timeout leaves the machine undefined
    // and must be followed by checkpoint restore.
    bool invoke_guest(std::uint16_t addr, const Registers& in, std::uint64_t max_steps, Registers& out,
                      std::string& error);

    // Called before every instruction, with the guest PC and the opcode ALREADY FETCHED. The
    // interpreter runs that opcode as soon as the hook returns — the hook cannot cancel it — so a
    // native routine that replaces a body must also arrange for the fetched opcode to be harmless.
    // That is what ret_stubs() below is for. The return value is unused today and kept so a future
    // hook can report "handled" without changing every call site.
    using ExecuteHook = std::function<bool(std::uint16_t pc, std::uint8_t opcode)>;
    void on_execute(ExecuteHook hook);

    // A semantic watch is cheaper and more composable than another general execution hook: the
    // C++ callback runs only when the guest reaches `address`. The core still performs its one
    // unlikely callback-presence branch per instruction, but diagnostics/overrides retain the
    // single general hook independently. Watches are installed during boot and live until this
    // Machine is destroyed.
    using ExecuteWatch = std::function<void()>;
    void watch_execute(std::uint16_t address, ExecuteWatch watch);

    // Called before every guest memory WRITE, with the address and the byte about to be stored.
    // Observation only: the hook cannot cancel the write, because a watchpoint that could change
    // the run is not a watchpoint. Separate from the execution callback, so a write watch and a
    // register trace can be active at once.
    //
    // This answers a question execution tracing structurally cannot: "who changed this byte".
    // Issue #37 is the case — every one of the 33 instructions that stores to wMainGameState was
    // traced and none of them runs, yet the value changes, so the write is indirect and no search
    // of the disassembly for the symbol will ever find it.
    using WriteHook = std::function<void(std::uint16_t addr, std::uint8_t value)>;
    void on_write(WriteHook hook);

    // Makes the CPU FETCH `$c9` (ret) at each of these addresses instead of the byte that is really
    // there. The ROM is untouched; only the instruction fetch is answered differently, so the
    // original body is still in memory, still disassembles, and still runs the moment the stub is
    // removed. Paired with an on_execute hook that does the routine's work natively, this is a
    // whole-routine override with correct control flow: the hook computes, the synthesised `ret`
    // returns.
    //
    // A stub applies ONLY to an instruction fetch — an address read as DATA reads its real byte.
    // The two are told apart by the program counter, which during a fetch has already been stepped
    // past the byte being read. Both cases are counted, and stub_report() prints the counts,
    // because "the stub never fired" and "the stub fired every time" look identical from outside.
    void set_ret_stubs(std::span<const std::uint16_t> addresses);
    void stub_report() const;

    GB_gameboy_s* raw() { return gb_.get(); }

    // Called from SameBoy's C callbacks. Public because a C trampoline cannot be a friend, not
    // because anything above this layer should call them.
    void dispatch_execute(std::uint16_t pc, std::uint8_t opcode);
    void dispatch_write(std::uint16_t addr, std::uint8_t value);
    std::uint8_t dispatch_read(std::uint16_t addr, std::uint8_t data);
    void dispatch_lcd_line(std::uint8_t line);

  private:
    // Wraps GB_get_direct_access; the int is a GB_direct_access_t, kept untyped so this header does
    // not have to drag SameBoy's headers into everything that renders.
    std::span<const std::uint8_t> direct(int access) const;
    bool load_core_state(std::span<const std::uint8_t> state, std::string& error);
    bool load_core_state_transactionally(std::span<const std::uint8_t> state, std::uint8_t target_buttons,
                                         std::string& error);
    void apply_buttons_to_core(std::uint8_t buttons);

    struct Deleter {
        void operator()(GB_gameboy_s* gb) const;
    };
    std::unique_ptr<GB_gameboy_s, Deleter> gb_;
    std::unique_ptr<std::uint32_t[]> pixels_;
    ExecuteHook execute_hook_;
    struct ExecuteWatchEntry {
        int next = -1;
        ExecuteWatch watch;
    };
    // SameBoy must still cross its public execution callback while semantic observers are active,
    // but dispatch inside the port is O(watches at this PC), not O(all native subsystems) for
    // every guest opcode. Multiple owners may deliberately share one presentation boundary.
    std::array<int, 65536> execute_watch_heads_{};
    std::vector<ExecuteWatchEntry> execute_watches_;
    WriteHook write_hook_;
    std::vector<std::uint16_t> ret_stubs_; // sorted; almost always one or two entries
    std::uint64_t stub_fetches_    = 0;    // fetches answered with $c9
    std::uint64_t stub_data_reads_ = 0;    // reads of the same address that were NOT fetches
    std::uint64_t frames_          = 0;
    std::vector<PpuLineState> ppu_lines_;
    bool ppu_capture_enabled_ = false;
    bool loaded_              = false;
    bool running_             = false;
    std::uint8_t buttons_     = 0;
    Model model_              = Model::kDmg;
    std::shared_ptr<const int> rom_identity_;
};

} // namespace ffa::gb
