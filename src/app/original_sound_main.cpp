// Records what the original sounds like: the user's ROM at its title, asked for one song or one sound effect or both.
// tools/check_sound.py runs it and compares the recording with our own sound chip (issue 0254).
// Mono 16-bit samples at 32768 Hz go to standard output.
#include <cstdint>
#include <cstdio>
#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

#include <Core/gb.h>

#include "core/rom_source.h"
#include "gb/machine.h"
#include "gb/symbols.h"
#include "lucent/config.h"
#include "lucent/log.h"

namespace {

std::vector<std::int16_t> g_samples;
constexpr int kSampleRate  = 32768;
constexpr int kTitleFrames = 200; // the title screen is up and its song plays
constexpr int kQuietFrames = 60;  // after its song is stopped

void take_sample(GB_gameboy_t*, GB_sample_t* sample) {
    g_samples.push_back(static_cast<std::int16_t>((sample->left + sample->right) / 2));
}

} // namespace

int main(int argc, char** argv) {
    lucent::config::set_prefix("FFA_");
    std::filesystem::path project_dir = std::filesystem::current_path(), rom;
    int music = 0, effect = 0, effect_frame = 0, frames = 600;
    for (int index = 1; index + 1 < argc; index += 2) {
        const std::string_view name = argv[index];
        const std::string value     = argv[index + 1];
        if (name == "--project-dir") project_dir = value;
        else if (name == "--rom") rom = value;
        else if (name == "--music") music = std::stoi(value);
        else if (name == "--effect") effect = std::stoi(value);
        else if (name == "--effect-frame") effect_frame = std::stoi(value);
        else if (name == "--frames") frames = std::stoi(value);
        else {
            lucent::error("sound", "unknown argument {}", name);
            return 2;
        }
    }
    ffa::load_dotenv(project_dir / ".env");
    const auto loaded = ffa::load_roms(project_dir, rom);
    ffa::gb::SymbolTable symbols;
    ffa::gb::Machine machine;
    std::string error = loaded.error;
    if (!loaded.ok || !symbols.load(project_dir / "third_party/FFA-Disassembly/rom.sym", error) ||
        !machine.load(loaded.roms->base.data, error)) {
        lucent::error("sound", "{}", error);
        return 1;
    }
    const auto song = symbols.address_of("hCurrentMusic"), sound = symbols.address_of("hSFX");
    if (!song || !sound) {
        lucent::error("sound", "no symbols for the sound engine's requests");
        return 1;
    }
    GB_set_sample_rate(machine.raw(), kSampleRate);
    GB_set_highpass_filter_mode(machine.raw(), GB_HIGHPASS_ACCURATE);
    GB_apu_set_sample_callback(machine.raw(), take_sample);
    for (int frame = 0; frame < kTitleFrames; ++frame) machine.run_frame();
    machine.poke(*song, 0);
    for (int frame = 0; frame < kQuietFrames; ++frame) machine.run_frame();
    g_samples.clear();
    if (music) machine.poke(*song, static_cast<std::uint8_t>(music));
    for (int frame = 0; frame < frames; ++frame) {
        if (effect && frame == effect_frame) machine.poke(*sound, static_cast<std::uint8_t>(effect));
        machine.run_frame();
    }
    return std::fwrite(g_samples.data(), 2, g_samples.size(), stdout) == g_samples.size() ? 0 : 1;
}
