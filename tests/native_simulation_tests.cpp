#include <cmath>
#include <optional>
#include <print>
#include <string_view>

#include "game/native_simulation.h"

namespace {

int g_checks   = 0;
int g_failures = 0;

void check(bool condition, std::string_view description) {
    ++g_checks;
    if (!condition) {
        ++g_failures;
        std::println("FAIL  {}", description);
    }
}

bool near(float left, float right) { return std::abs(left - right) < 1.0e-6f; }

class TestSurface final : public ffa::game::NativeNavigationSurface {
  public:
    std::optional<float> floor = 2.0f;
    mutable int requests       = 0;

    std::optional<float> floor_for_step(const ffa::game::NativePosition&, float, float) const override {
        ++requests;
        return floor;
    }
};

void test_oracle_movement_cadence() {
    TestSurface surface;
    ffa::game::NativeSimulation simulation({.x = 5.0f, .y = 2.0f, .z = 4.0f});
    for (int tick = 0; tick < 20; ++tick) simulation.tick({.right = true}, surface);

    check(near(simulation.player().position.x, 6.25f), "20 east ticks reproduce FFA's observed 20-pixel displacement");
    check(near(simulation.player().position.y, 2.0f) && near(simulation.player().position.z, 4.0f),
          "cardinal movement leaves the other plan axis unchanged and follows the floor");
    check(simulation.player().facing == ffa::game::NativeFacing::kEast && simulation.player().walking,
          "a successful east step faces east and reports walking");
    check(simulation.tick_count() == 20 && surface.requests == 20,
          "every moving native tick makes exactly one navigation request");
}

void test_direction_priority_and_blocking() {
    TestSurface surface;
    ffa::game::NativeSimulation simulation({.x = 1.0f, .y = 0.0f, .z = 1.0f});
    simulation.tick({.right = true, .down = true}, surface);
    check(near(simulation.player().position.x, 1.0f + ffa::game::NativeSimulation::kPlayerStep) &&
              near(simulation.player().position.z, 1.0f),
          "right wins over down exactly as FFA's input branch order specifies");

    surface.floor.reset();
    simulation.tick({.up = true}, surface);
    check(simulation.player().facing == ffa::game::NativeFacing::kNorth,
          "a blocked step still turns the player toward the requested direction");
    check(!simulation.player().walking && near(simulation.player().position.z, 1.0f),
          "a rejected floor query moves neither plan coordinate nor walking state");

    const int prior_requests = surface.requests;
    simulation.tick({}, surface);
    check(surface.requests == prior_requests && !simulation.player().walking,
          "an idle tick does not ask geometry a fictional movement question");
}

void test_geometry_supplies_height_only() {
    TestSurface surface;
    surface.floor = 7.5f;
    ffa::game::NativeSimulation simulation({.x = 3.0f, .y = 1.0f, .z = 2.0f});
    simulation.tick({.down = true}, surface);
    check(near(simulation.player().position.x, 3.0f) && near(simulation.player().position.y, 7.5f) &&
              near(simulation.player().position.z, 2.0f + ffa::game::NativeSimulation::kPlayerStep),
          "geometry supplies elevation without rewriting FFA's requested plan movement");
}

} // namespace

int main() {
    test_oracle_movement_cadence();
    test_direction_priority_and_blocking();
    test_geometry_supplies_height_only();
    std::println("{} check(s) run, {} failed", g_checks, g_failures);
    return g_failures == 0 ? 0 : 1;
}
