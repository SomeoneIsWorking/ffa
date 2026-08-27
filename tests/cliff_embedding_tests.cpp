#include <array>
#include <cstdint>
#include <print>
#include <string>
#include <string_view>
#include <vector>

#include "world/cliff_embedding.h"

namespace {
int g_checks   = 0;
int g_failures = 0;

void check(bool condition, std::string_view description) {
    ++g_checks;
    if (condition) return;
    ++g_failures;
    std::println("FAIL  {}", description);
}
} // namespace

int main() {
    using namespace ffa::world;

    {
        const std::array relations = {
            CliffRelation{.upper = 1, .lower = 0, .pictured_depth = 3},
            CliffRelation{.upper = 1, .lower = 2, .pictured_depth = 2},
            CliffRelation{.upper = 2, .lower = 0, .pictured_depth = 3},
        };
        std::vector<int> levels;
        std::string error;
        check(solve_plateau_levels(3, 0, relations, levels, error) && levels == std::vector<int>({0, 2, 1}),
              "the direct-3 versus indirect-5 contradiction becomes one consistent partial order");

        const std::array cyclic = {
            CliffRelation{.upper = 1, .lower = 2, .pictured_depth = 1},
            CliffRelation{.upper = 2, .lower = 1, .pictured_depth = 1},
        };
        check(!solve_plateau_levels(3, 0, cyclic, levels, error) && error.contains("directed cycle"),
              "a non-embeddable ordering cycle is rejected");

        const std::array orphaned = {
            CliffRelation{.upper = 1, .lower = 0, .pictured_depth = 1},
        };
        check(!solve_plateau_levels(3, 0, orphaned, levels, error) && error.contains("no descending ordering path"),
              "an unconstrained plateau is rejected instead of receiving an invented level");
    }

    {
        std::vector<PlateauHeightAnchor> parsed;
        std::string error;
        check(parse_plateau_height_calibrations("# map-space anchor\nplateau 3 4 2.75\n", parsed, error) &&
                  parsed == std::vector{PlateauHeightAnchor{.x = 3, .z = 4, .height = 2.75f}},
              "plateau calibration parses one map-space anchor");
        check(!parse_plateau_height_calibrations("plateau 3 4 2\nplateau 3 4 3\n", parsed, error) &&
                  error.contains("duplicates coordinate"),
              "plateau calibration rejects duplicate anchors");

        constexpr int kWidth  = 10;
        constexpr int kHeight = 8;
        std::array<std::uint8_t, kWidth * kHeight> transitions{};
        for (int z = 1; z <= 2; ++z) {
            for (int x = 0; x < kWidth; ++x) { transitions[static_cast<std::size_t>(z * kWidth + x)] = 1; }
        }
        const std::array calibration = {PlateauHeightAnchor{.x = 0, .z = 0, .height = 2.5f}};
        CliffEmbedding calibrated;
        check(calibrated.build(transitions, kWidth, kHeight, calibration, error) && calibrated.heights().size() == 2 &&
                  calibrated.heights()[0] == 2.5f && calibrated.heights()[1] == 0.0f &&
                  calibrated.surface_at(0, 1)->heights == std::array{2.5f, 2.5f, 1.25f, 1.25f} &&
                  calibrated.stats().calibrated_components == 1 && calibrated.stats().max_height == 2.5f,
              "metric height deforms the complete cliff run without changing its topology");

        const std::array reversed = {PlateauHeightAnchor{.x = 0, .z = 0, .height = -1.0f}};
        check(!calibrated.build(transitions, kWidth, kHeight, reversed, error) &&
                  error.contains("positive finite height"),
              "a non-positive calibrated height is rejected at the embedding boundary");
        check(calibrated.build(transitions, kWidth, kHeight, error) && calibrated.valid(),
              "the uncalibrated diagnostic path remains constructible");

        transitions.fill(0);
        for (const int z : {1, 3}) {
            for (int x = 0; x < kWidth; ++x) { transitions[static_cast<std::size_t>(z * kWidth + x)] = 1; }
        }
        const std::array order_reversed = {
            PlateauHeightAnchor{.x = 0, .z = 0, .height = 0.5f},
            PlateauHeightAnchor{.x = 0, .z = 2, .height = 1.0f},
        };
        check(!calibrated.build(transitions, kWidth, kHeight, order_reversed, error) &&
                  error.contains("reverses upper/lower relation"),
              "positive authored heights that reverse FFA contour order are rejected");
        check(!calibrated.build(transitions, kWidth, kHeight,
                                std::span<const PlateauHeightAnchor>(order_reversed).first<1>(), error) &&
                  error.contains("first missing component"),
              "a partial authored height table is rejected instead of mixing calibrated and ordinal levels");
    }

    std::println("[cliff_embedding_tests] {} check(s), {} failure(s)", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
