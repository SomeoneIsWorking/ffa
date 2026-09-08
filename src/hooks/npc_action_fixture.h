#pragma once

#include <cstdint>
#include <span>
#include <string>
#include <vector>

#include "gb/machine.h"

namespace ffa::gb {
class SymbolTable;
}

namespace ffa::hooks {

enum class NpcCollisionOutcome : std::uint8_t { kAllowed, kBlocked };

struct NpcActionCase {
    std::string id;
    std::uint8_t action                 = 0;
    NpcCollisionOutcome collision       = NpcCollisionOutcome::kAllowed;
    std::uint8_t direction              = 0;
    std::uint8_t source_x               = 0;
    std::uint8_t source_y               = 0;
    std::uint8_t npc_type               = 0;
    std::uint8_t collision_flags        = 0;
    std::uint8_t movement_speed         = 0;
    std::uint8_t object_speed           = 0;
    std::uint8_t default_movement_speed = 0;
    std::uint16_t stats_pointer         = 0;
    std::uint16_t npc_data_pointer      = 0;
    std::vector<std::uint8_t> pose_selector_bytes;
};

struct NpcActionState {
    std::uint8_t action                          = 0;
    std::uint8_t phase                           = 0;
    std::uint8_t behavior_delay                  = 0;
    std::uint8_t movement_speed                  = 0;
    std::uint8_t pending_pose_selector           = 0;
    std::uint8_t runtime_06                      = 0;
    std::uint8_t action_counter                  = 0;
    std::uint8_t direction                       = 0;
    std::uint8_t object_direction                = 0;
    std::uint8_t collision_flags                 = 0;
    std::uint8_t source_x                        = 0;
    std::uint8_t source_y                        = 0;
    bool coordinate_high_bits_toggled            = false;
    bool operator==(const NpcActionState&) const = default;
};

struct NpcActionTick {
    int index              = 0;
    int collision_calls    = 0;
    bool preflight_present = false;
    NpcActionState before;
    NpcActionState after;
};

// Mutating guest fixture for the live NPC action oracle. This is intentionally a hooks owner, not
// a probe: it installs one collision-result override and writes an isolated NPC/object record so
// every public action can be exercised from the same checkpoint.
class NpcActionFixture {
  public:
    bool bind(const gb::SymbolTable& symbols, std::span<const std::uint8_t> rom, std::string& error);
    void install(gb::Machine& machine);
    bool measure_spawn_object_speed(gb::Machine& machine, std::string& error);

    bool make_case(std::uint8_t action, NpcCollisionOutcome collision, std::uint8_t direction, std::uint8_t source_x,
                   std::uint8_t source_y, NpcActionCase& test_case, std::string& error) const;
    bool prepare(gb::Machine& machine, const NpcActionCase& test_case, std::string& error);
    bool tick(gb::Machine& machine, int index, NpcActionTick& tick, std::string& error);
    NpcActionState sample(const gb::Machine& machine) const;

  private:
    std::uint8_t npc_type_for(std::uint8_t action) const;
    bool rom_byte(std::uint8_t bank, std::uint16_t address, std::uint8_t& value) const;

    std::span<const std::uint8_t> rom_;
    std::uint16_t npc_run_behavior_     = 0;
    std::uint16_t object_runtime_       = 0;
    std::uint16_t npc_runtime_          = 0;
    std::uint16_t npc_data_table_       = 0;
    std::uint16_t npc_stats_table_      = 0;
    std::uint16_t collision_routine_    = 0;
    std::uint16_t bank_stack_           = 0;
    std::uint16_t bank_stack_pointer_   = 0;
    std::uint16_t move_gridless_object_ = 0;
    std::uint16_t main_game_flags_      = 0;
    std::uint16_t spawn_npc_            = 0;
    std::uint16_t create_object_        = 0;
    std::uint8_t spawn_object_speed_    = 0;
    bool collision_allowed_             = true;
    bool coordinate_high_bits_toggled_  = false;
    int collision_calls_                = 0;
    bool bound_                         = false;
};

} // namespace ffa::hooks
