#pragma once

#include <cstddef>
#include <cstdint>
#include <iosfwd>
#include <string>

#include "hooks/npc_action_fixture.h"

namespace ffa::probe {

// Machine-readable observation sink for the forced live-guest action run. It owns no stimulus and
// mutates no guest state; the hooks fixture supplies cases and raw before/after snapshots.
class NpcActionTraceWriter {
  public:
    explicit NpcActionTraceWriter(std::ostream& output) : output_(output) {}

    bool write_metadata(std::string_view rom_sha1, int declared_cases, std::string& error);
    bool write_case(const hooks::NpcActionCase& test_case, const hooks::NpcActionState& initial, std::string& error);
    bool write_tick(const hooks::NpcActionCase& test_case, const hooks::NpcActionTick& tick, std::string& error);

    std::size_t cases() const { return cases_; }
    std::size_t ticks() const { return ticks_; }

  private:
    bool good(std::string& error) const;
    void write_state(const hooks::NpcActionState& state, bool include_object_direction);

    std::ostream& output_;
    std::size_t cases_ = 0;
    std::size_t ticks_ = 0;
};

} // namespace ffa::probe
