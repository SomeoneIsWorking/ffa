#include "hooks/npc_action_fixture.h"

#include <array>
#include <format>

#include "gb/symbols.h"

namespace ffa::hooks {
namespace {

constexpr std::uint8_t kNpcObjectSlot        = 7;
constexpr std::uint16_t kObjectStride        = 0x10;
constexpr std::uint16_t kNpcRuntimeStride    = 0x18;
constexpr std::uint16_t kNpcDataStride       = 0x18;
constexpr std::uint16_t kNpcStatsStride      = 0x0E;
constexpr std::uint16_t kMbc2RomBankRegister = 0x2100;
constexpr std::uint64_t kCpuStepBudget       = 100'000;

std::string_view direction_name(std::uint8_t direction) {
    switch (direction) {
    case 1: return "east";
    case 2: return "west";
    case 4: return "north";
    case 8: return "south";
    case 5: return "northeast";
    case 6: return "northwest";
    case 9: return "southeast";
    case 10: return "southwest";
    default: return "invalid";
    }
}

bool require_symbol(const gb::SymbolTable& symbols, std::string_view name, std::uint8_t expected_bank,
                    std::uint16_t& address, std::string& error) {
    const gb::Symbol* symbol = symbols.find(name);
    if (!symbol) {
        error = std::format("NPC action fixture requires symbol {}", name);
        return false;
    }
    if (symbol->bank != expected_bank) {
        error = std::format("NPC action fixture expected {} in bank ${:02x}, found bank ${:02x}", name, expected_bank,
                            symbol->bank);
        return false;
    }
    address = symbol->addr;
    return true;
}

} // namespace

bool NpcActionFixture::bind(const gb::SymbolTable& symbols, std::span<const std::uint8_t> rom, std::string& error) {
    if (rom.empty()) {
        error = "NPC action fixture requires the executed ROM bytes";
        return false;
    }
    rom_ = rom;
    if (!require_symbol(symbols, "npcRunBehavior", 0x03, npc_run_behavior_, error) ||
        !require_symbol(symbols, "wObjectRuntimeData", 0x00, object_runtime_, error) ||
        !require_symbol(symbols, "wNpcRuntimeData", 0x00, npc_runtime_, error) ||
        !require_symbol(symbols, "npcDataTable", 0x03, npc_data_table_, error) ||
        !require_symbol(symbols, "npcStatsTable", 0x03, npc_stats_table_, error) ||
        !require_symbol(symbols, "checkObjectTileCollisions", 0x00, collision_routine_, error) ||
        !require_symbol(symbols, "wBankStack", 0x00, bank_stack_, error) ||
        !require_symbol(symbols, "hBankStackPointer", 0x00, bank_stack_pointer_, error) ||
        !require_symbol(symbols, "wMainGameStateFlags", 0x00, main_game_flags_, error) ||
        !require_symbol(symbols, "spawnNPC", 0x03, spawn_npc_, error) ||
        !require_symbol(symbols, "createObject", 0x00, create_object_, error) ||
        !require_symbol(symbols, "moveGridlessObject", 0x00, move_gridless_object_, error))
        return false;
    std::uint8_t entry_opcode = 0;
    if (!rom_byte(0x03, npc_run_behavior_, entry_opcode) || entry_opcode != 0x23) {
        error = "npcRunBehavior symbol does not point at its proved INC HL entry in the supplied ROM";
        return false;
    }
    bound_ = true;
    error.clear();
    return true;
}

void NpcActionFixture::install(gb::Machine& machine) {
    const std::array<std::uint16_t, 1> stubs{collision_routine_};
    machine.set_ret_stubs(stubs);
    machine.on_execute([this, &machine](std::uint16_t pc, std::uint8_t) {
        if (pc == move_gridless_object_ && machine.registers().de == 0x8080)
            coordinate_high_bits_toggled_ = !coordinate_high_bits_toggled_;
        if (pc != collision_routine_) return false;
        ++collision_calls_;
        auto registers = machine.registers();
        registers.af   = static_cast<std::uint16_t>((registers.af & 0xFF00) | (collision_allowed_ ? 0x00 : 0x80));
        machine.set_registers(registers);
        return true;
    });
}

bool NpcActionFixture::measure_spawn_object_speed(gb::Machine& machine, std::string& error) {
    gb::Machine::GuestCheckpoint checkpoint;
    if (!machine.capture_checkpoint(checkpoint, error)) return false;
    int calls = 0;
    const std::array<std::uint16_t, 1> stubs{create_object_};
    machine.set_ret_stubs(stubs);
    machine.on_execute([this, &machine, &calls](std::uint16_t pc, std::uint8_t) {
        if (pc != create_object_) return false;
        ++calls;
        auto registers      = machine.registers();
        spawn_object_speed_ = registers.a();
        // Observe the real spawn argument, then refuse allocation. No spawn result is manufactured.
        registers.af = 0xFF00;
        registers.bc = static_cast<std::uint16_t>((registers.bc & 0xFF00) | 0xFF);
        machine.set_registers(registers);
        return true;
    });
    machine.poke(0xFFFF, 0);
    machine.poke(0xFF0F, 0);
    machine.poke(kMbc2RomBankRegister, 3);
    auto in = machine.registers();
    in.bc   = npc_type_for(0x04);
    in.de   = 0x4050;
    in.sp   = 0xDFF0;
    gb::Machine::Registers out;
    const bool invoked = machine.invoke_guest(spawn_npc_, in, kCpuStepBudget, out, error);
    install(machine);
    if (!invoked || !machine.restore_checkpoint(checkpoint, error)) return false;
    if (calls != 1 || spawn_object_speed_ == 0 || out.c() != 0xFF) {
        error = std::format("spawn stride probe observed {} createObject calls, stride {}, result ${:02x}", calls,
                            spawn_object_speed_, out.c());
        return false;
    }
    return true;
}

bool NpcActionFixture::make_case(std::uint8_t action, NpcCollisionOutcome collision, std::uint8_t direction,
                                 std::uint8_t source_x, std::uint8_t source_y, NpcActionCase& test_case,
                                 std::string& error) const {
    if (!bound_ || spawn_object_speed_ == 0) {
        error = "NPC action fixture requires binding and a measured spawn object speed";
        return false;
    }
    const bool supported = action == 0x04 || action == 0x05 || action == 0x0E || action == 0x0F ||
                           (action >= 0x20 && action <= 0x3F) || (action >= 0x44 && action <= 0x5F) ||
                           (action >= 0x64 && action <= 0x7F) || (action >= 0x90 && action <= 0x9F) || (action >= 0xB0 && action <= 0xBF) ||
                           (action >= 0xC4 && action <= 0xDF);
    if (!supported) {
        error = std::format("${:02x} is not a supported NPC oracle action", action);
        return false;
    }
    const bool diagonal = direction == 5 || direction == 6 || direction == 9 || direction == 10;
    if (direction != 1 && direction != 2 && direction != 4 && direction != 8 &&
        !((action == 0x04 || action == 0x05) && diagonal)) {
        error = "NPC action fixture direction must be cardinal, or diagonal for step actions04/05";
        return false;
    }
    if (source_x >= 160 || source_y >= 128) {
        error = "NPC action fixture source must start inside the 160x128-pixel room";
        return false;
    }

    const std::uint8_t npc_type  = npc_type_for(action);
    const std::uint16_t data     = static_cast<std::uint16_t>(npc_data_table_ + npc_type * kNpcDataStride);
    std::uint8_t collision_flags = 0;
    std::uint8_t stat_index      = 0;
    if (!rom_byte(0x03, data, collision_flags) || !rom_byte(0x03, static_cast<std::uint16_t>(data + 1), stat_index)) {
        error = std::format("NPC type ${:02x} record falls outside the supplied ROM", npc_type);
        return false;
    }
    const std::uint16_t stats = static_cast<std::uint16_t>(npc_stats_table_ + stat_index * kNpcStatsStride);
    std::uint8_t speed        = 0;
    if (!rom_byte(0x03, stats, speed)) {
        error = std::format("NPC type ${:02x} stats record falls outside the supplied ROM", npc_type);
        return false;
    }

    test_case                 = {};
    test_case.id              = std::format("{:02x}.{}.{}", action, direction_name(direction),
                                            collision == NpcCollisionOutcome::kAllowed ? "allowed" : "blocked");
    test_case.action          = action;
    test_case.collision       = collision;
    test_case.direction       = direction;
    test_case.source_x        = source_x;
    test_case.source_y        = source_y;
    test_case.npc_type        = npc_type;
    test_case.collision_flags = collision_flags;
    // Poison the mutable speed so a no-op restore cannot agree with the guest by coincidence.
    test_case.movement_speed         = action == 0x0F ? static_cast<std::uint8_t>(speed ^ 0xFF) : speed;
    test_case.object_speed           = spawn_object_speed_;
    test_case.default_movement_speed = speed;
    test_case.stats_pointer          = stats;
    test_case.npc_data_pointer       = data;
    for (std::uint16_t offset = 0x0A; offset <= 0x0F; ++offset) {
        std::uint8_t value = 0;
        if (!rom_byte(0x03, static_cast<std::uint16_t>(data + offset), value)) {
            error = "NPC pose-selector bytes fall outside the supplied ROM";
            return false;
        }
        test_case.pose_selector_bytes.push_back(value);
    }
    error.clear();
    return true;
}

bool NpcActionFixture::prepare(gb::Machine& machine, const NpcActionCase& test_case, std::string& error) {
    if (!bound_) {
        error = "NPC action fixture is not bound";
        return false;
    }
    collision_allowed_            = test_case.collision == NpcCollisionOutcome::kAllowed;
    collision_calls_              = 0;
    coordinate_high_bits_toggled_ = false;

    for (std::uint16_t slot = 0; slot < 20; ++slot)
        machine.poke(static_cast<std::uint16_t>(object_runtime_ + slot * kObjectStride), 0xFF);

    const std::uint16_t object = static_cast<std::uint16_t>(object_runtime_ + kNpcObjectSlot * kObjectStride);
    for (std::uint16_t offset = 0; offset < kObjectStride; ++offset)
        machine.poke(static_cast<std::uint16_t>(object + offset), 0);
    machine.poke(object, test_case.direction);
    machine.poke(static_cast<std::uint16_t>(object + 1), test_case.object_speed);
    machine.poke(static_cast<std::uint16_t>(object + 2), test_case.collision_flags);
    machine.poke(static_cast<std::uint16_t>(object + 4), test_case.source_y);
    machine.poke(static_cast<std::uint16_t>(object + 5), test_case.source_x);

    for (std::uint16_t offset = 0; offset < kNpcRuntimeStride; ++offset)
        machine.poke(static_cast<std::uint16_t>(npc_runtime_ + offset), 0);
    machine.poke(npc_runtime_, kNpcObjectSlot);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 1), 1);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 2), test_case.movement_speed);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 3), 0xFF);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 4), test_case.action);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 5), 0);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 0x0C), 20);
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 0x10),
                 static_cast<std::uint8_t>(test_case.stats_pointer & 0xFF));
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 0x11),
                 static_cast<std::uint8_t>(test_case.stats_pointer >> 8));
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 0x12),
                 static_cast<std::uint8_t>(test_case.npc_data_pointer & 0xFF));
    machine.poke(static_cast<std::uint16_t>(npc_runtime_ + 0x13),
                 static_cast<std::uint8_t>(test_case.npc_data_pointer >> 8));

    machine.poke(0xFFFF, 0);           // interrupt enable
    machine.poke(main_game_flags_, 0); // Ordinary NPC physics: no scripted collision bypass or frozen direction.
    machine.poke(0xFF0F, 0);           // pending interrupt flags
    machine.poke(bank_stack_pointer_, static_cast<std::uint8_t>(bank_stack_ & 0xFF));
    machine.poke(bank_stack_, 3);          // current bank restored after nested bank01 calls
    machine.poke(kMbc2RomBankRegister, 3); // MBC2 requires address bit 8; bank03 owns the action code
    if (machine.rom_bank() != 3) {
        error = std::format("NPC action fixture selected ROM bank 3 but machine reports bank {}", machine.rom_bank());
        return false;
    }
    error.clear();
    return true;
}

bool NpcActionFixture::tick(gb::Machine& machine, int index, NpcActionTick& tick, std::string& error) {
    if (!bound_) {
        error = "NPC action fixture is not bound";
        return false;
    }
    tick                   = {};
    tick.index             = index;
    tick.before            = sample(machine);
    const int calls_before = collision_calls_;

    auto in = machine.registers();
    in.hl   = npc_runtime_;
    in.sp   = 0xDFF0;
    gb::Machine::Registers out;
    if (!machine.invoke_guest(npc_run_behavior_, in, kCpuStepBudget, out, error)) return false;

    tick.after             = sample(machine);
    tick.collision_calls   = collision_calls_ - calls_before;
    tick.preflight_present = tick.before.phase == 0 && tick.before.behavior_delay == 1 && tick.collision_calls > 0;
    error.clear();
    return true;
}

NpcActionState NpcActionFixture::sample(const gb::Machine& machine) const {
    const std::uint16_t object = static_cast<std::uint16_t>(object_runtime_ + kNpcObjectSlot * kObjectStride);
    return NpcActionState{
        .action                       = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 4)),
        .phase                        = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 5)),
        .behavior_delay               = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 1)),
        .movement_speed               = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 2)),
        .pending_pose_selector        = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 3)),
        .runtime_06                   = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 6)),
        .action_counter               = machine.peek(static_cast<std::uint16_t>(npc_runtime_ + 7)),
        .direction                    = static_cast<std::uint8_t>(machine.peek(object) & 0x0F),
        .object_direction             = machine.peek(object),
        .collision_flags              = machine.peek(static_cast<std::uint16_t>(object + 2)),
        .source_x                     = machine.peek(static_cast<std::uint16_t>(object + 5)),
        .source_y                     = machine.peek(static_cast<std::uint16_t>(object + 4)),
        .coordinate_high_bits_toggled = coordinate_high_bits_toggled_,
    };
}

std::uint8_t NpcActionFixture::npc_type_for(std::uint8_t action) const {
    if (action <= 0x9F) return 0x14; // Jellyfish: live row $12 selector
    if (action <= 0xBF) return 0x15; // Swampman: live row $16 selector
    return 0x12;                     // Goblin: live alternate-action owner
}

bool NpcActionFixture::rom_byte(std::uint8_t bank, std::uint16_t address, std::uint8_t& value) const {
    if (address >= 0x8000) return false;
    if (address < 0x4000) bank = 0;
    const std::size_t offset = static_cast<std::size_t>(bank) * 0x4000 +
                               (address < 0x4000 ? address : static_cast<std::uint16_t>(address - 0x4000));
    if (offset >= rom_.size()) return false;
    value = rom_[offset];
    return true;
}

} // namespace ffa::hooks
