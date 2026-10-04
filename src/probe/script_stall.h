// CAN THE EXPLORER LEAVE THIS SCRIPT? Named, measured, and separated from the explorer so the
// question can be asked of a sequence of frames without booting a ROM.
//
// ── WHY THIS EXISTS ─────────────────────────────────────────────────────────────────────────────
//
// Issue #41: `--explore` under `--dx` from dx.state visited 2 distinct rooms in 6000-30000 frames,
// reported 622 unstick presses every one of which happened while the game held the input, and ended
// still frozen in wMainGameState $10. A tool that hangs is a FAILED MEASUREMENT: those presses
// produced no movement, and the room count the run went on to print was coverage it did not collect.
// The explorer only presses buttons, so it can only leave a construct the game lets a button leave.
// The honest response to one it cannot is to stop pressing and say which construct it is on.
//
// ── THE QUESTION, WHICH IS NOT "is the game frozen" ──────────────────────────────────────────────
//
// Dialogs are frozen, and so are fades and shutters; all three are ordinary play — 862 of 3000
// frames of an ordinary explore run are frozen. A detector keyed on that refuses on the first dialog.
//
// The question is whether the SCRIPT ENGINE is ADVANCING, and the guest says where it is: the opcode
// byte getNextScriptInstruction (bank00:$3727) last fetched lives in wScriptCommand, its operands are
// at wScriptPointerLow/High, and the code they live in is named by wScriptBank. Every real construct
// moves at least one of them within a few frames — measured over a 2600-frame explore run,
// wScriptCommand changed 61 times, about one change every 43 frames. A sequence in which none of them
// moves, with the player frozen and neither the player nor the room changing, is a construct rather
// than a wait.
//
// ── THE GUEST'S SIDE OF IT, and every address that matters when this fires ───────────────────────
//
//   gameStateScript (bank00:$3254) is the per-frame dispatcher while wMainGameState is $10. It
//   clears bit 0 of wWindowFlags at $325a and RE-ASSERTS it at $325e whenever anything set it during
//   the frame.
//   scriptOpCodeEND (bank00:$3297) is what releases the game: it restores wMainGameState from
//   wScriptMainGameStateBackup at $32aa — and only if bit 0 of wWindowFlags is CLEAR, because $329a
//   is `bit 0,A / ret NZ`.
//   $32a7 is the only place that backup is written back into wMainGameState. The script path's other
//   two references to it ($39a7, $3ce6) copy it to wWindowMainGameStateBackup instead. So once END has
//   returned at $329c nothing else in the ROM releases the game: a construct that keeps bit 0
//   asserted holds wMainGameState $10 for good, and no button reaches it. That is the shape of the
//   construct this watch exists to name, and it is why the answer is to stop rather than to press
//   harder — a human pressing harder presses exactly as long as the explorer did.
//
// A header because the evidence is a SEQUENCE and a sequence is what a test can build without a ROM,
// and because a header needs no build-system line: this project compiles its sources from an explicit
// list in CMakeLists.txt, which is not this file's to edit.
#pragma once

#include <cstdint>
#include <format>
#include <string>

#include "game/state.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/log.h"

namespace ffa::probe {

// The guest's own "where am I" inside the script engine, read live.
struct ScriptState {
    std::uint8_t command = 0, window_flags = 0, bank = 0;
    std::uint16_t pointer                     = 0;
    bool operator==(const ScriptState&) const = default;
};

class ScriptStallWatch {
  public:
    // Four seconds. Long enough that no genuine script reaches it — see the measurement above — and
    // short enough that a caller finds out inside one screen of frames rather than at the end of a
    // 60000-frame run. `run()` counts consecutive REPEATS of an unchanged frame; the first frame seen
    // is the baseline they are measured against, so a stall is kFrames frames after that baseline.
    static constexpr int kFrames = 240;

    // The fields the watch reads. All zero until bind() succeeds, and a watch that was never bound
    // never decides a stall — an explorer that cannot NAME a construct can still explore, and must
    // say so rather than refusing on nothing.
    bool bind(const gb::SymbolTable& symbols, std::string& error) {
        struct Want {
            std::uint16_t* dst;
            const char* name;
        };
        const Want wants[] = {{&a_.w_script_command, "wScriptCommand"},
                              {&a_.w_window_flags, "wWindowFlags"},
                              {&a_.w_script_pointer_low, "wScriptPointerLow"},
                              {&a_.w_script_pointer_high, "wScriptPointerHigh"},
                              {&a_.w_script_bank, "wScriptBank"}};
        for (const auto& w : wants) {
            const auto addr = symbols.address_of(w.name);
            if (!addr) {
                error = std::format("the explorer cannot name a script stall: {} is not in rom.sym. "
                                    "Run ./scripts/build-rom.sh — without it a construct the "
                                    "explorer cannot pass would be reported as a room count.",
                                    w.name);
                a_    = Addrs{};
                return false;
            }
            *w.dst = *addr;
        }
        return true;
    }

    // Feed one frame. Returns true on the frame the stall is DECIDED; the explorer stops pressing
    // buttons from there and report() names what it is stuck on.
    bool observe(const gb::Machine& machine, const game::Snapshot& s) {
        if (a_.w_script_command == 0) return false;
        const ScriptState now{machine.peek(a_.w_script_command), machine.peek(a_.w_window_flags),
                              machine.peek(a_.w_script_bank),
                              static_cast<std::uint16_t>(machine.peek(a_.w_script_pointer_low) |
                                                         machine.peek(a_.w_script_pointer_high) << 8)};
        const auto& p       = s.player_entity();
        const bool moved    = have_pos_ && (p.x != x_ || p.y != y_);
        const bool new_room = have_pos_ && (s.room.map != room_map_ || s.room.x != room_x_ || s.room.y != room_y_);
        x_                  = p.x;
        y_                  = p.y;
        room_map_           = s.room.map;
        room_x_             = s.room.x;
        room_y_             = s.room.y;
        have_pos_           = true;

        if (s.main_state == 0x00 || moved || new_room || !have_prev_ || !(now == prev_)) {
            run_       = 0;
            prev_      = now;
            have_prev_ = true;
            decided_   = false;
            return false;
        }
        ++run_;
        if (run_ < kFrames) return false;
        decided_ = true;
        if (reported_) return false;
        reported_ = true;
        frames_ += run_;
        state_        = s.main_state;
        command_      = now.command;
        window_flags_ = now.window_flags;
        bank_         = now.bank;
        pointer_      = now.pointer;
        return true;
    }

    bool stalled() const { return decided_; }
    int run() const { return run_; }
    long stalled_frames() const { return frames_; }

    // Loud, and FIRST: every other number an explore run prints was collected while this watch had
    // the explorer stopped, so a reader who takes them as coverage has been misled by the tool rather
    // than by the game.
    void report(int total_frames) const {
        if (!decided_) return;
        lucent::error("explore",
                      "STALLED IN A SCRIPT CONSTRUCT THE EXPLORER CANNOT PASS — it only presses "
                      "buttons, so it can only leave a construct the game lets a button leave. The "
                      "guest is at wMainGameState ${:02x} (bit 3 of wMainGameStateFlags freezes the "
                      "player), wScriptCommand ${:02x}, script pointer ${:04x} in bank ${:02x}, "
                      "wWindowFlags ${:02x} (bit 0 is {}). {} of {} frame(s) were spent here with the "
                      "opcode, the script pointer and the script bank ALL unchanged, so no opcode is "
                      "executing. Read the rooms, steps and exits below as what the tool did while "
                      "stopped, NOT as coverage: reproduce with --watch wMainGameState --watch "
                      "wScriptCommand --watch wWindowFlags, or reach the room with --rom-room, which "
                      "builds it from the ROM instead of walking to it.",
                      static_cast<unsigned>(state_), static_cast<unsigned>(command_), static_cast<unsigned>(pointer_),
                      static_cast<unsigned>(bank_), static_cast<unsigned>(window_flags_),
                      (window_flags_ & 1) != 0 ? "SET" : "clear", frames_, total_frames);
    }

    // The rule on its own, for a test that wants to drive a sequence and nothing else. `observe` is
    // this plus the reading of the guest.
    bool observe_state(const ScriptState& now, bool frozen, bool moved, bool new_room) {
        if (!frozen || moved || new_room || !have_prev_ || !(now == prev_)) {
            run_       = 0;
            prev_      = now;
            have_prev_ = true;
            decided_   = false;
            return false;
        }
        ++run_;
        if (run_ < kFrames) return false;
        decided_ = true;
        return true;
    }

  private:
    struct Addrs {
        std::uint16_t w_script_command = 0, w_window_flags = 0;
        std::uint16_t w_script_pointer_low = 0, w_script_pointer_high = 0, w_script_bank = 0;
    } a_{};
    ScriptState prev_{};
    bool have_prev_ = false, have_pos_ = false, decided_ = false, reported_ = false;
    int run_            = 0;
    long frames_        = 0;
    std::uint8_t state_ = 0, command_ = 0, window_flags_ = 0, bank_ = 0;
    std::uint16_t pointer_ = 0;
    std::uint8_t x_ = 0, y_ = 0, room_map_ = 0, room_x_ = 0, room_y_ = 0;
};

} // namespace ffa::probe
