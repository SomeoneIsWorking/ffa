#include "probe/npc_action_trace.h"

#include <ostream>

namespace ffa::probe {

bool NpcActionTraceWriter::write_metadata(std::string_view rom_sha1, int declared_cases, std::string& error) {
    output_ << "{\"record\":\"metadata\",\"schema\":\"ffa.npc-action-oracle/v1\","
               "\"producer\":\"sameboy-byte-identical-guest\",\"rom_sha1\":\""
            << rom_sha1 << "\",\"declared_cases\":" << declared_cases << "}\n";
    return good(error);
}

bool NpcActionTraceWriter::write_case(const hooks::NpcActionCase& test_case, const hooks::NpcActionState& initial,
                                      std::string& error) {
    output_ << "{\"record\":\"case\",\"case_id\":\"" << test_case.id
            << "\",\"action\":" << static_cast<int>(test_case.action) << ",\"collision\":\""
            << (test_case.collision == hooks::NpcCollisionOutcome::kAllowed ? "allowed" : "blocked")
            << "\",\"direction\":" << static_cast<int>(test_case.direction)
            << ",\"npc_type\":" << static_cast<int>(test_case.npc_type)
            << ",\"collision_flags\":" << static_cast<int>(test_case.collision_flags)
            << ",\"movement_speed\":" << static_cast<int>(test_case.movement_speed)
            << ",\"default_movement_speed\":" << static_cast<int>(test_case.default_movement_speed)
            << ",\"source_x\":" << static_cast<int>(test_case.source_x)
            << ",\"source_y\":" << static_cast<int>(test_case.source_y) << ",\"pose_selector_bytes\":[";
    for (std::size_t index = 0; index < test_case.pose_selector_bytes.size(); ++index) {
        if (index != 0) output_ << ',';
        output_ << static_cast<int>(test_case.pose_selector_bytes[index]);
    }
    output_ << "],\"initial\":";
    write_state(initial);
    output_ << "}\n";
    ++cases_;
    return good(error);
}

bool NpcActionTraceWriter::write_tick(const hooks::NpcActionCase& test_case, const hooks::NpcActionTick& tick,
                                      std::string& error) {
    output_ << "{\"record\":\"tick\",\"case_id\":\"" << test_case.id << "\",\"tick\":" << tick.index
            << ",\"collision_calls\":" << tick.collision_calls
            << ",\"preflight_present\":" << (tick.preflight_present ? "true" : "false") << ",\"before\":";
    write_state(tick.before);
    output_ << ",\"after\":";
    write_state(tick.after);
    output_ << "}\n";
    ++ticks_;
    return good(error);
}

bool NpcActionTraceWriter::good(std::string& error) const {
    if (output_) {
        error.clear();
        return true;
    }
    error = "writing the NPC action trace failed";
    return false;
}

void NpcActionTraceWriter::write_state(const hooks::NpcActionState& state) {
    output_ << "{\"action\":" << static_cast<int>(state.action) << ",\"phase\":" << static_cast<int>(state.phase)
            << ",\"behavior_delay\":" << static_cast<int>(state.behavior_delay)
            << ",\"movement_speed\":" << static_cast<int>(state.movement_speed)
            << ",\"pending_pose_selector\":" << static_cast<int>(state.pending_pose_selector)
            << ",\"runtime_06\":" << static_cast<int>(state.runtime_06)
            << ",\"action_counter\":" << static_cast<int>(state.action_counter)
            << ",\"direction\":" << static_cast<int>(state.direction)
            << ",\"collision_flags\":" << static_cast<int>(state.collision_flags)
            << ",\"source_x\":" << static_cast<int>(state.source_x)
            << ",\"source_y\":" << static_cast<int>(state.source_y)
            << ",\"coordinate_high_bits_toggled\":" << (state.coordinate_high_bits_toggled ? "true" : "false") << '}';
}

} // namespace ffa::probe
