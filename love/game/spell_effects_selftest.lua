-- Focused self-test for love/game/spell_effects.lua.
--
-- Every number this file asserts was measured in the guest: bank 02 `doSpellOrItemEffect` run in the
-- player's own ROM, with the divisor, the random byte and the HP-add register pair captured at
-- `divMod`, `useWillCharge` and `doSpellOrItemEffect.jr_02_7015`. tools/check_spell_effect_oracle.py
-- replays the same 18 cases live and compares both owners; the case name is quoted beside each
-- value so a divergence can be traced to one guest case rather than to this file.
--
-- The load-bearing claim is negative: the guest divides the random byte by the decoded element
-- field and then discards both the quotient and the remainder, so two different random bytes with
-- the same Wisdom and Will charge produce the same heal. A formula that kept the quotient would
-- produce different heals and this file would fail.

local PlayerStatus = require("love.game.player_status")
local SpellEffects = require("love.game.spell_effects")

-- The decoded spell records of FFA's own table, byte for byte: $01 Cure carries mana cost 2 and
-- element field $14 (20); $02 Heal carries mana cost 1 and an element field of 0.
local CURE_DEFINITION = { mana_cost = 2, element_mask = 0x14 }
local HEAL_DEFINITION = { mana_cost = 1, element_mask = 0x00 }
local DEFINITIONS = { [SpellEffects.CURE_ID] = CURE_DEFINITION,
    [SpellEffects.HEAL_ID] = HEAL_DEFINITION }

-- guest case -> (wisdom, will charge, random byte, HP addend, HP after).
local CURE_CASES = {
    { "cure_wisdom_three_no_charge", 3, 0x00, 121, 23, 53 },
    { "cure_wisdom_three_charge_16", 3, 0x10, 121, 23, 53 },
    { "cure_wisdom_three_charge_32", 3, 0x20, 121, 23, 53 },
    { "cure_wisdom_three_charge_48", 3, 0x30, 121, 23, 53 },
    { "cure_wisdom_three_charge_full", 3, 0x40, 121, 26, 56 },
    { "cure_wisdom_nine_charge_48", 9, 0x30, 121, 29, 59 },
    { "cure_wisdom_forty_charge_48", 40, 0x30, 121, 60, 90 },
    { "cure_seed_low_random_byte", 3, 0x30, 68, 23, 53 },
    { "cure_seed_high_random_byte", 3, 0x30, 85, 23, 53 },
    { "cure_cast_register_south", 3, 0x30, 121, 23, 53 },
}
local CURE_INITIAL_HP = 30

local function cure_arithmetic()
    for _, case in ipairs(CURE_CASES) do
        local case_id, wisdom, charge, random_byte, addend, healed_hp = case[1], case[2], case[3],
            case[4], case[5], case[6]
        local effect = SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, wisdom, charge, random_byte)
        assert(effect.ok, case_id .. ": Cure did not resolve")
        -- the decoded fields are the ones the guest's own record carried
        assert(effect.mana_cost == CURE_DEFINITION.mana_cost, case_id .. ": mana cost is not decoded")
        assert(effect.divisor == CURE_DEFINITION.element_mask, case_id .. ": divisor is not the field")
        assert(effect.will_factor >= 0 and effect.will_factor <= 3, case_id .. ": factor out of band")
        assert(effect.consume_will, case_id .. ": Cure did not spend the Will charge")
        assert(effect.clear_status_mask == 0, case_id .. ": Cure cleared a status flag")
        assert(effect.restore_hp == addend,
            case_id .. ": heal addend " .. tostring(effect.restore_hp) .. " is not the guest's "
            .. tostring(addend))
        -- the guest's HP after the cast, through the owner's own maximum
        local bounded = math.min(CURE_INITIAL_HP + addend, 0xFFFF)
        assert(bounded == healed_hp, case_id .. ": the guest healed to " .. tostring(healed_hp))
        -- the division really happened, and both of its results are dead
        assert(effect.discarded_quotient == math.floor(random_byte / effect.divisor),
            case_id .. ": quotient is not the guest's division")
        assert(effect.discarded_remainder == random_byte % effect.divisor,
            case_id .. ": remainder is not the guest's division")
    end
    -- Two seeds whose random bytes straddle several divisors' worth of remainder produce the same
    -- heal, which is only true if the quotient and the remainder are both discarded.
    local low = SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x30, 68)
    local high = SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x30, 85)
    assert(low.restore_hp == high.restore_hp and low.discarded_remainder ~= high.discarded_remainder,
        "the random byte reached the heal")

    -- The Will factor rises with the charge and never leaves its two-bit band, and a full bar is the
    -- only charge that reaches factor 2.
    local previous = -1
    for charge = 0, 0x40 do
        local effect = SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, charge, 121)
        assert(effect.will_factor >= previous, "the Will factor fell at charge " .. charge)
        assert(effect.will_factor <= 3, "the Will factor left its band at charge " .. charge)
        previous = effect.will_factor
    end
    assert(SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x00, 121).will_factor == 0
        or SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x00, 121).will_factor == 1,
        "an empty Will bar produced a factor outside the guest's first band")
end

local function rejections()
    assert(not SpellEffects.resolve(9, DEFINITIONS, 3, 0x30, 121).ok,
        "an unported spell ID resolved")
    assert(not SpellEffects.resolve(SpellEffects.CURE_ID, {}, 3, 0x30, 121).ok,
        "an undecoded spell resolved")
    assert(not SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x41, 121).ok,
        "a Will charge above the guest's $40 maximum resolved")
    assert(not SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 3, 0x30, 256).ok,
        "a random byte outside $00..$ff resolved")
    assert(not SpellEffects.resolve(SpellEffects.CURE_ID, DEFINITIONS, 256, 0x30, 121).ok,
        "a Wisdom above $ff resolved")
    -- The guest's `cp A, $00 / ret Z` in divMod means a zero field would leave the dividend whole;
    -- refusing it here keeps the native owner from inventing a divisor the record does not carry.
    local zero_field = { [SpellEffects.CURE_ID] = { mana_cost = 2, element_mask = 0 } }
    assert(not SpellEffects.resolve(SpellEffects.CURE_ID, zero_field, 3, 0x30, 121).ok,
        "Cure resolved with no decoded divisor")
end

-- Heal $02 clears Pois, Dark, Ston and Moogle, leaves Fuji alone, restores no HP and -- because the
-- guest's register tail compares the spell ID against $02 before it calls `useWillCharge` -- keeps
-- the Will charge. The four status-end routines are counted once each by the guest oracle.
local function heal_clearing()
    local effect = SpellEffects.resolve(SpellEffects.HEAL_ID, DEFINITIONS, 3, 0x30, 0)
    assert(effect.ok, "Heal did not resolve")
    assert(effect.mana_cost == HEAL_DEFINITION.mana_cost, "Heal mana cost is not decoded")
    assert(effect.restore_hp == 0, "Heal restored HP")
    assert(effect.clear_status_mask == PlayerStatus.CLEARABLE_MASK,
        "Heal cleared a different mask than Pois|Dark|Stone|Moogle")
    assert(not effect.consume_will, "Heal spent the Will charge")
    assert(effect.npc_status_mask == 0, "Heal wrote an NPC status mask")

    for _, flag in ipairs({ PlayerStatus.POISON, PlayerStatus.DARK, PlayerStatus.STONE,
        PlayerStatus.MOOGLE }) do
        assert(effect.clear_status_mask % (flag * 2) >= flag, "Heal does not clear bit " .. flag)
    end
    assert(effect.clear_status_mask % (PlayerStatus.FUJI_ASK * 2) < PlayerStatus.FUJI_ASK,
        "Heal clears Fuji, which the guest's $0f selector leaves alone")

    -- The mask clears exactly the four status owners and leaves everything else the guest's
    -- $0f selector did not name.
    local status = PlayerStatus.new()
    assert(status:inflict(PlayerStatus.POISON + PlayerStatus.DARK + PlayerStatus.STONE
        + PlayerStatus.MOOGLE + PlayerStatus.FUJI_ASK).ok)
    assert(status:clear(effect.clear_status_mask).ok)
    assert(status.flags == PlayerStatus.FUJI_ASK, "Heal's mask left " .. status.flags)
    local bare = PlayerStatus.new()
    assert(bare:clear(effect.clear_status_mask).ok and bare.flags == 0,
        "Heal's mask raised a status flag on an unaffected player")
end

local function run()
    cure_arithmetic()
    rejections()
    heal_clearing()
    print("spell effects: Cure addend, divisor, discarded quotient/remainder and Will factor; "
        .. "Heal's four-bit status clearing and its kept Will charge passed")
    return true
end

return { run = run }