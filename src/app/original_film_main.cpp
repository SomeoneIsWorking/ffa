// Plays the original through a recording of its pad, frame by frame, for the comparison with our game (plan 0196).
// Raw 160x144 RGBA pictures go to standard output, and every room and story flag to a log.
// tools/film_original.py reads the recording, runs this and encodes the pictures.
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <format>
#include <fstream>
#include <iterator>
#include <map>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

namespace fs = std::filesystem;

struct Options {
    fs::path project_dir = fs::current_path();
    fs::path rom, keys, log;
    fs::path fights; // every frame of every boss fight, and every loss of health, or nothing
    long skip  = 0; // the machine's frame that the first recorded frame is held in
    long every = 4; // one picture for so many frames
    long tail  = 0; // frames after the recording ends, in which A is tapped
    // Where the recorder's machine took another number of frames than ours: the frame, and by how many the keys move from it on.
    std::map<long, long> shifts;
};

bool parse_args(int argc, char** argv, Options& options) {
    for (int index = 1; index + 1 < argc; index += 2) {
        const std::string_view name = argv[index];
        const std::string value     = argv[index + 1];
        if (name == "--project-dir") options.project_dir = value;
        else if (name == "--rom") options.rom = value;
        else if (name == "--keys") options.keys = value;
        else if (name == "--log") options.log = value;
        else if (name == "--fights") options.fights = value;
        else if (name == "--skip") options.skip = std::stol(value);
        else if (name == "--every") options.every = std::stol(value);
        else if (name == "--tail") options.tail = std::stol(value);
        else if (name == "--shift") options.shifts[std::stol(value)] = std::stol(value.substr(value.find(':') + 1));
        else {
            lucent::error("film", "unknown argument {}", name);
            return false;
        }
    }
    return argc % 2 == 1 && !options.keys.empty() && !options.log.empty() && options.every > 0;
}

// What both games know: where the hero is and which story flags are set.
class Witness {
  public:
    Witness(const ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols, std::ostream& log)
        : machine_(machine), log_(log), map_(symbols.address_of("wMapNumber").value_or(0)),
          x_(symbols.address_of("wRoomX").value_or(0)), y_(symbols.address_of("wRoomY").value_or(0)),
          flags_(symbols.address_of("wScriptFlags").value_or(0)) {}

    bool bound() const { return map_ && x_ && y_ && flags_; }

    void note(long frame) {
        const auto room = std::format("{:02X}({},{})", machine_.peek(map_), machine_.peek(x_), machine_.peek(y_));
        if (room != room_) log_ << frame << "\troom\t" << (room_ = room) << '\n';
        for (int index = 0; index < 128; ++index) {
            const int bit  = 0x80 >> (index % 8);
            const bool set = machine_.peek(static_cast<std::uint16_t>(flags_ + index / 8)) & bit;
            if (set && !set_[index]) log_ << frame << "\tflag\t" << std::format("{:02X}.{}", index / 8, index % 8) << '\n';
            set_[index] = set;
        }
    }

  private:
    const ffa::gb::Machine& machine_;
    std::ostream& log_;
    std::uint16_t map_, x_, y_, flags_;
    std::string room_;
    std::array<bool, 128> set_{};
};

// What a boss fight is made of, for playing it again in our game (tools/story/duel.lua): the held keys and the memory both games know.
class FightWitness {
  public:
    FightWitness(const ffa::gb::Machine& machine, const ffa::gb::SymbolTable& symbols, std::ostream& log)
        : machine_(machine), log_(log), boss_hp_(symbols.address_of("wCurrentBossHP").value_or(0)),
          hp_(symbols.address_of("wHPLow").value_or(0)),
          ranges_{{{symbols.address_of("wMainGameState").value_or(0), 1}, {symbols.address_of("wRndState0").value_or(0), 2},
                   {symbols.address_of("wMapNumber").value_or(0), 1}, {symbols.address_of("wRoomX").value_or(0), 1},
                   {symbols.address_of("wRoomY").value_or(0), 1}, {symbols.address_of("wWillCharge").value_or(0), 1},
                   {symbols.address_of("wEquippedWeapon").value_or(0), 5}, {hp_, 0x1E},
                   {symbols.address_of("wObjectRuntimeData").value_or(0), 20 * 16}, {boss_hp_, 2}}} {}

    bool bound() const {
        return std::ranges::all_of(ranges_, [](const auto& range) { return range.first != 0; });
    }

    void note(long frame, int held) {
        const int hp = word(hp_), boss = word(boss_hp_);
        if (hp < last_hp_) log_ << frame << "\thurt\t" << last_hp_ << '\t' << hp << '\t' << boss << '\n';
        last_hp_ = hp;
        if (boss == 0 && last_boss_ == 0) return;
        last_boss_ = boss;
        log_ << frame << "\tfight\t" << std::format("{:02x}", held);
        for (const auto& [start, length] : ranges_) {
            log_ << '\t';
            for (int offset = 0; offset < length; ++offset)
                log_ << std::format("{:02x}", machine_.peek(static_cast<std::uint16_t>(start + offset)));
        }
        log_ << '\n';
    }

  private:
    int word(std::uint16_t address) const { return machine_.peek(address) | machine_.peek(static_cast<std::uint16_t>(address + 1)) << 8; }

    const ffa::gb::Machine& machine_;
    std::ostream& log_;
    std::uint16_t boss_hp_, hp_;
    std::array<std::pair<std::uint16_t, int>, 10> ranges_;
    int last_hp_ = 0, last_boss_ = 0;
};

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    Options options;
    if (!parse_args(argc, argv, options)) {
        lucent::error("film", "needs --keys FILE --log FILE [--skip N] [--every N] [--tail N] [--fights FILE] [--shift FRAME:BY]...");
        return 2;
    }
    ffa::load_dotenv(options.project_dir / ".env");
    const auto loaded = ffa::load_roms(options.project_dir, options.rom);
    ffa::gb::SymbolTable symbols;
    ffa::gb::Machine machine;
    std::string error = loaded.error;
    if (!loaded.ok || !symbols.load(options.project_dir / "third_party/FFA-Disassembly/rom.sym", error) ||
        !machine.load(loaded.roms->base.data, error)) {
        lucent::error("film", "{}", error);
        return 1;
    }
    std::ifstream keys_file(options.keys, std::ios::binary);
    const std::vector<std::uint8_t> keys{std::istreambuf_iterator<char>(keys_file), {}};
    std::ofstream log(options.log);
    Witness witness(machine, symbols, log);
    std::ofstream fights_log;
    if (!options.fights.empty()) fights_log.open(options.fights);
    FightWitness fights(machine, symbols, fights_log);
    if (keys.empty() || !log || !witness.bound() || !fights.bound()) {
        lucent::error("film", "no keys, no log or no symbols");
        return 1;
    }
    long shift      = 0;
    const long last = static_cast<long>(keys.size()) + options.skip + options.tail;
    for (long frame = 0; frame < last; ++frame) {
        if (const auto moved = options.shifts.find(frame); moved != options.shifts.end()) shift += moved->second;
        const long at  = frame - options.skip - shift;
        // The recording ends with its last needed press; the ending's talk is read on from there.
        const int read = at >= static_cast<long>(keys.size()) && frame % 48 < 3 ? 1 << static_cast<int>(ffa::gb::Button::kA) : 0;
        const int held = at >= 0 && at < static_cast<long>(keys.size()) ? keys[static_cast<std::size_t>(at)] : read;
        for (int button = 0; button < 8; ++button)
            machine.set_button(static_cast<ffa::gb::Button>(button), held >> button & 1);
        machine.run_frame();
        witness.note(frame);
        if (fights_log.is_open()) fights.note(frame, held);
        if (frame % options.every == 0) {
            const auto picture = machine.framebuffer();
            if (std::fwrite(picture.data(), 4, picture.size(), stdout) != picture.size()) return 1;
        }
    }
    log << last << "\tend\t\n";
    return 0;
}
