-- Focused proof for the three source-derived ordering claims this owner closes.
--
-- 0106 -- the OAM X-flip attribute reaches the billboard. bank00 setFrameForObject $0828-$0889 picks
-- one of a metasprite row's four three-byte entries and setMetaspriteForObject $088a-$08a9 copies
-- that entry's FIRST byte into both sprite attribute bytes of the object's shadow OAM, so the byte
-- is the OAM attributes field and its bit 5 ($20) is the DMG X flip. love/assets/npc.lua and
-- love/assets/player.lua decode it as `attr`; love/render/sprite_geometry.lua is the only owner
-- that acts on it. The east-facing rows also REVERSE their two tile numbers, so the flip has to
-- mirror each 8x8 tile about its own centre in table order -- mirroring the composed image would
-- swap the halves twice. Everything below is decoded from the byte-identical ROM; no flip is
-- asserted from a hand-written attribute byte.
--
-- 0120 -- selecting equipment re-projects the combat values. bank02 jp_02_5877 $5877-$587d stores
-- the menu's new function and then calls calulateAPDP $57d6-$57fd, which derives AP from
-- getEquippedWeaponAP $5b9d plus wStatPower and DP from the equipped helm and armor defense bytes
-- plus wStatStamina. getEquippedElementalResistances 00:$3dd3-$3ddd is the equipped ARMOR's
-- offset-$0c field only, and bank09 $4428-$4430 reduces a resisted projectile to power - (power >> 2).
-- The selection is driven through the shipping NativeMenu, so the refresh asserted here is the same
-- call the product makes.
--
-- 0135 -- the status is applied only after FFA's infliction window. bank01 playerHit $50ac-$50f8
-- subtracts HP, plays $0d, rolls `swap(rand) & rand & statusMask & $0f` and calls giveStatusEffect.
-- bank02 giveStatusEffect $77af-$77d7 opens dialog $20; startStatusEffectAfterWindow $7827-$7857 --
-- reachable only from windowCloseStatusEffectInflicted $781e-$7826 -- is what applies the status
-- and selects the temporary music ($12 under Moogle, $1e otherwise). windowStatusEffectInflicted-
-- DrawStatus $77f1-$781d rotates the nibble-swapped mask one bit per call from bit 7 down, so the
-- labels run Moog, Ston, Dark, Pois, and each drawn label hands the menu to $26 windowWaitForAnyButton
-- $4814, a dismissal the player has to make with a fresh press.

local Equipment = require("love.assets.equipment")
local Input = require("love.input")
local Inventory = require("love.game.inventory")
local ItemTables = require("love.assets.item_tables")
local NativeMenu = require("love.game.native_menu")
local Npc = require("love.assets.npc")
local PlayerAssets = require("love.assets.player")
local PlayerCombat = require("love.game.player_combat")
local PlayerStatus = require("love.game.player_status")
local Projectile = require("love.assets.projectile")
local ProjectileDamage = require("love.game.projectile_damage")
local Projection = require("love.render.projection")
local RomSource = require("love.assets.rom_source")
local SpriteGeometry = require("love.render.sprite_geometry")
local StatusInfliction = require("love.game.status_infliction")

local Selftest = {}

local ROM_PATH = "third_party/FFA-Disassembly/rom.gb"
local OAM_X_FLIP_BIT = 0x20
-- bank00 setFrameForObject $085d-$0875 reads the direction byte's bit 0, then bit 1, then bit 2 and
-- falls through to south, so a metasprite table's own direction indices are east, west, north, south.
local EAST, WEST = 0, 1
-- A DMG sprite is eight pixels across and the geometry owner builds actors two tiles wide.
local TILE_WIDTH = 8
local BANNER_PIXELS = 16
-- love/render/sprite_geometry.lua world_offset lays a billboard column along the camera's right axis.
local HORIZONTAL_SCALE = Projection.RIGHT[1]
-- love/render/sprite_geometry.lua divides a pixel offset by sixteen to reach world units.
local PIXELS_PER_WORLD_UNIT = 16

local function require_(condition, message)
    if not condition then error(message, 3) end
end

local function overlaps(first, second)
    local bit = 1
    while bit <= 0x80 do
        if math.floor(first / bit) % 2 == 1 and math.floor(second / bit) % 2 == 1 then return true end
        bit = bit * 2
    end
    return false
end

local function read_rom()
    local file, open_error = io.open(ROM_PATH, "rb")
    require_(file, "the FFA ROM is missing (" .. tostring(open_error) .. "); run scripts/build-rom.sh")
    local bytes = file:read("*a")
    file:close()
    -- scripts/build-rom.sh proves this image byte-identical to the ROM the guest ran and
    -- RomSource.BASE_ROM_SHA1 is that image's identity; the size is the check available without a
    -- LÖVE hashing owner, so a different image fails here rather than decoding quietly.
    require_(#bytes == RomSource.BASE_ROM_SIZE,
        string.format("%s has %d bytes, not the FFA base image %d", ROM_PATH, #bytes,
            RomSource.BASE_ROM_SIZE))
    return bytes
end

-- love/render/sprite_geometry.lua world_offset maps a billboard column c to (c - width / 2) / 16 in
-- world units along Projection.RIGHT, so this inverts the pair.
-- It emits one quad per opaque source pixel, leading with the pixel's own column and carrying the
-- next column as the quad's far edge, so a quad's first vertex names the pixel it came from.
local function quad_column(vertex_x)
    local exact = vertex_x / HORIZONTAL_SCALE * PIXELS_PER_WORLD_UNIT + BANNER_PIXELS * 0.5
    require_(math.abs(exact - math.floor(exact + 0.5)) < 1e-9,
        "an actor billboard corner does not land on a whole pixel column")
    return math.floor(exact + 0.5)
end

-- Bit 6 turns the columns over top to bottom, on its own; the X-flip checks leave it as the pose has it.
local function y_flip_only(pose)
    return pose.attr and math.floor(pose.attr / 0x40) % 2 * 0x40 or 0
end

-- The guest's X flip mirrors each 8x8 tile about that tile's own centre and leaves the decoded tile
-- order alone, so quad for quad a flipped billboard leads with the same source pixel, mirrored inside
-- its own tile band and one pixel wide. A mirror about the billboard centre would instead move the
-- quad into the neighbouring band, and a reversed tile order would swap the two bands' contents.
local function check_tiled_mirror(pose)
    local carried = SpriteGeometry.build(pose)
    local cleared = SpriteGeometry.build({ tiles = pose.tiles, attr = y_flip_only(pose) })
    require_(#carried == #cleared,
        "the OAM attributes byte changed the billboard's opaque pixel count")
    for quad = 1, #carried, 6 do
        local flipped = quad_column(carried[quad][1])
        local plain = quad_column(cleared[quad][1])
        require_(math.floor(flipped / TILE_WIDTH) == math.floor(plain / TILE_WIDTH),
            string.format("quad at column %d moved into another tile's band, so the flip was not in place",
                plain))
        require_(flipped % TILE_WIDTH == TILE_WIDTH - 1 - plain % TILE_WIDTH,
            string.format("quad at column %d landed on column %d, not its own tile's mirror", plain,
                flipped))
        require_(quad_column(carried[quad + 1][1]) - flipped == 1
            and quad_column(cleared[quad + 1][1]) - plain == 1,
            "the mirrored billboard's quad is not one pixel wide")
        require_(carried[quad][2] == cleared[quad][2] and carried[quad + 2][2] == cleared[quad + 2][2],
            "the X flip moved a billboard quad vertically")
    end
    return #carried
end

-- Whether an unflipped billboard's opaque pixels already sit on their own tile's mirror line. A pose
-- that is self-mirrored would look the same flipped, so its flip would prove nothing.
local function is_self_mirrored(pose)
    local mesh = SpriteGeometry.build({ tiles = pose.tiles })
    local columns = {}
    for quad = 1, #mesh, 6 do
        local column = quad_column(mesh[quad][1])
        columns[column] = (columns[column] or 0) + 1
    end
    for column, count in pairs(columns) do
        local partner = math.floor(column / TILE_WIDTH) * TILE_WIDTH
            + (TILE_WIDTH - 1 - column % TILE_WIDTH)
        if (columns[partner] or 0) ~= count then return false end
    end
    return true
end

-- Every production path that hands a pose to the geometry owner: the decoded actor table the NPC
-- owner reads, and the decoded player pose set with its form tables. An actor row whose metasprite
-- addresses a tile its own tile-order table never loaded is refused by the decoder, which is what
-- NpcActor:refresh_pose turns into a presentation boundary; such a row contributes no pose here.
local function all_actor_poses(rom)
    local poses, refused = {}, 0
    for actor_id = 0, Npc.NPC_DATA_RECORD_COUNT - 1 do
        local definition = Npc.decode_actor_definition(rom, actor_id)
        require_(definition, string.format("NPC $%02x has no decoded definition", actor_id))
        for direction = 0, PlayerAssets.DIRECTION_COUNT - 1 do
            for animation = 0, 2 do
                local pose = Npc.decode_pose(definition, direction, animation)
                if pose then
                    poses[#poses + 1] = pose
                else
                    refused = refused + 1
                end
            end
        end
    end
    local pose_set = PlayerAssets.decode_pose_set(rom)
    require_(pose_set, "the player pose set has no decoded poses")
    for _, pose in ipairs(pose_set.poses) do poses[#poses + 1] = pose end
    for _, form in pairs(pose_set.forms) do
        for _, pose in ipairs(form.poses) do poses[#poses + 1] = pose end
    end
    return poses, refused
end

-- ------------------------------------------------------------------ 0106: the OAM X flip

local function check_oam_x_flip(rom)
    local flipped, unflipped, unsymmetric = 0, 0, 0
    for _, pose in ipairs(all_actor_poses(rom)) do
        local bit_five = pose.attr ~= nil
            and math.floor(pose.attr / OAM_X_FLIP_BIT) % 2 == 1
        if bit_five then
            flipped = flipped + 1
            check_tiled_mirror(pose)
        else
            -- A form table carries no metasprite row, so it has no OAM byte to act on; either way
            -- the attributes byte alone decides, and clearing it must reproduce the pose exactly.
            unflipped = unflipped + 1
            local carried = SpriteGeometry.build(pose)
            local cleared = SpriteGeometry.build({ tiles = pose.tiles, attr = y_flip_only(pose) })
            require_(#carried == #cleared,
                "the OAM attributes byte changed the billboard's opaque pixel count")
            for index = 1, #cleared do
                for axis = 1, 7 do
                    require_(carried[index][axis] == cleared[index][axis],
                        "a billboard drawn without OAM bit 5 differs from its own decoded tiles")
                end
            end
            if not is_self_mirrored(pose) then unsymmetric = unsymmetric + 1 end
        end
    end
    require_(flipped > 0 and unflipped > 0,
        "the decoded actor tables carry no OAM attributes byte to act on")
    require_(unsymmetric > 0,
        "every unflipped decoded billboard already mirrored, so the flip proves nothing")

    -- The flip reaches screen space through the same shared projection the renderer uses, so the
    -- claim covers the billboard a player sees and not only the mesh a host would upload.
    local projection = Projection.new({ x = 0, y = 0, z = 0 }, 320, 240, 8)
    local anchor = { x = 0.5, y = 0, z = 0.5 }
    local rabbite = Npc.decode_actor_definition(rom, Npc.TARGET_ACTOR_ID)
    local east = Npc.decode_pose(rabbite, EAST, 0)
    require_(east.attr ~= nil,
        "the Rabbites' decoded east pose carries no OAM attributes byte for the billboard")
    require_(math.floor(east.attr / OAM_X_FLIP_BIT) % 2 == 1,
        string.format("the Rabbites' east pose attributes $%02x claim no X flip", east.attr))
    require_(check_tiled_mirror(east) > 0, "the east-facing billboard is empty")
    require_(not is_self_mirrored(east),
        "the Rabbites' east-facing tiles are symmetric, so their mirror proves nothing")
    local mesh = SpriteGeometry.build(east)
    local left, right = math.huge, -math.huge
    for _, vertex in ipairs(mesh) do
        local x = projection:screen({ x = anchor.x + vertex[1], y = anchor.y + vertex[2],
            z = anchor.z + vertex[3] })
        left, right = math.min(left, x), math.max(right, x)
    end
    require_(right > left, "the mirrored billboard spans no horizontal range on screen")

    -- The player's own metasprite table (playerMetaspriteTable 01:$4752) gives the east row the
    -- attribute byte $20 and the west, north and south rows $00, so the same owner has to mirror the
    -- player facing east and leave every other facing alone.
    local player_set = PlayerAssets.decode_pose_set(rom)
    require_(player_set, "the player pose set has no decoded poses")
    local player_east = PlayerAssets.decode_pose(rom, EAST, false)
    local player_west = PlayerAssets.decode_pose(rom, WEST, false)
    require_(player_east and player_west, "the player metasprite rows did not decode")
    require_(type(player_east.attr) == "number" and type(player_west.attr) == "number",
        "the decoded player poses carry no OAM attributes byte, so the billboard cannot mirror")
    require_(math.floor(player_east.attr / OAM_X_FLIP_BIT) % 2 == 1,
        string.format("the east-facing player pose carries attributes %s, which claim no X flip",
            tostring(player_east.attr)))
    require_(math.floor(player_west.attr / OAM_X_FLIP_BIT) % 2 == 0,
        string.format("the west-facing player pose carries attributes $%02x, which claim an X flip",
            player_west.attr))
    require_(check_tiled_mirror(player_east) > 0, "the east-facing player billboard is empty")
    require_(not is_self_mirrored(player_west),
        "the west-facing player tiles are symmetric, so their staying unflipped proves nothing")

    -- The east row is the one that carries the flip, and its two tile numbers are reversed against
    -- the unflipped rows -- the double swap a whole-image mirror would get wrong.
    local flipped_row, plain_row
    for direction = 0, PlayerAssets.DIRECTION_COUNT - 1 do
        local pose = Npc.decode_pose(rabbite, direction, 0)
        if math.floor(pose.attr / OAM_X_FLIP_BIT) % 2 == 1 then flipped_row = pose else plain_row = pose end
    end
    require_(flipped_row and plain_row, "the Rabbites' table has no flipped and unflipped row")
    require_(flipped_row.destination_tiles[1] == plain_row.destination_tiles[2]
        and flipped_row.destination_tiles[2] == plain_row.destination_tiles[1],
        "the flipped row no longer reverses its two tile numbers")
    return flipped, unflipped
end

-- ------------------------------------------------ 0120: the post-selection re-projection

local function check_selection_reprojection(rom)
    local tables = ItemTables.decode_tables(rom)
    require_(tables, "the decoded item tables are unavailable")
    local combat = PlayerCombat.from_equipment(tables.equipment)
    require_(combat, "the decoded equipment table cannot form a new-game projection")
    local inventory = assert(Inventory.new(tables.items, tables.spells, tables.equipment))
    local installed = inventory:install_equipped_loadout({ weapon_id = combat.weapon_id,
        helm_id = combat.helm_id, armor_id = combat.armor_id, shield_id = combat.shield_id })
    require_(installed.ok, "the inventory refused the starting equipped loadout")
    for _, equipment_id in ipairs({ combat.weapon_id, combat.helm_id, combat.armor_id,
        combat.shield_id }) do
        require_(inventory:give_equipment(equipment_id).ok,
            string.format("the inventory refused the starting equipment $%02x", equipment_id))
    end
    -- $78b5-$78c5 exposes zero defense only while the Moogle bit is set, so these are the bases the
    -- guest carries with that bit clear.
    local stats = { power = 5, stamina = 4 }
    local starting = PlayerCombat.refresh_from_inventory(combat, inventory, stats, nil)
    require_(starting.ok, starting.error)

    -- An armor the decoded table gives the player and the starting armor does not: more defense, and
    -- an elemental resistance to re-project.
    local armor_id
    for equipment_id = 1, Equipment.RECORD_COUNT do
        local definition = tables.equipment[equipment_id]
        if definition and math.floor(definition.category_flags / PlayerCombat.CATEGORY_ARMOR) % 2 == 1
            and definition.bonus_mask ~= 0
            and definition.power > tables.equipment[combat.armor_id].power then
            armor_id = equipment_id
        end
    end
    require_(armor_id, "no decoded armor both resists an element and out-defends the starting armor")
    local armor = tables.equipment[armor_id]

    -- A decoded projectile the chosen armor resists, so the re-projection is observable in damage.
    local projectiles = Projectile.decode_definitions(rom)
    require_(projectiles, "the decoded projectile table is unavailable")
    local resisted
    for _, definition in ipairs(projectiles.definitions) do
        if definition.element ~= 0 and overlaps(armor.bonus_mask, definition.element)
            and definition.power > math.floor(definition.power / 4) then
            resisted = definition
        end
    end
    require_(resisted, "no decoded projectile loses a quarter of its power under that armor")
    local before = { ap = combat.total_ap, dp = combat.total_dp,
        resistances = combat.elemental_resistances }
    local plain_hit = ProjectileDamage.resolve(resisted.power, resisted.element, 0, before.dp,
        before.resistances, 0x80)
    require_(plain_hit.ok and not plain_hit.element_resisted,
        "the starting armor already resists the projectile this selection is judged on")

    -- The production selection: NativeMenu routes the entry by its decoded category and then calls
    -- the injected projection, exactly as the app wires it at startup.
    require_(inventory:give_equipment(armor_id).ok, "the inventory refused the new armor")
    local menu = NativeMenu.new(inventory, function()
        return PlayerCombat.refresh_from_inventory(combat, inventory, stats, nil)
    end)
    menu:handle(Input.MENU)
    for _ = NativeMenu.ITEMS + 1, NativeMenu.EQUIPMENT do menu:handle(Input.RIGHT) end
    require_(menu.page == NativeMenu.EQUIPMENT, "the menu did not reach the equipment page")
    local cursor
    for index, entry in ipairs(menu:entries()) do
        if entry.id == armor_id then cursor = index end
    end
    require_(cursor, "the newly given armor is not an equipment entry")
    menu.cursor = cursor
    local action = menu:handle(Input.A)
    require_(action and action.kind == "changed" and action.selected,
        "selecting owned equipment did not report a selection")
    require_(inventory.equipped_armor_id == armor_id,
        "the selection did not equip the armor its decoded category names")

    -- calulateAPDP $57d6-$57fd on the selected set.
    local expected_ap = (stats.power + tables.equipment[combat.weapon_id].power) % 256
    local expected_dp = (stats.stamina + tables.equipment[combat.helm_id].power + armor.power) % 256
    require_(combat.total_ap == expected_ap and combat.attack_power == expected_ap,
        string.format("selection left AP at %d, not the guest's %d", combat.total_ap, expected_ap))
    require_(combat.total_dp == expected_dp,
        string.format("selection left DP at %d, not the guest's %d", combat.total_dp, expected_dp))
    require_(combat.elemental_resistances == armor.bonus_mask,
        "selection left the elemental resistances at the starting armor's field")
    require_(combat.total_dp ~= before.dp or combat.elemental_resistances ~= before.resistances,
        "the chosen armor changed nothing, so the re-projection it drove proves nothing")

    -- jp_02_5877 $5877-$587d calls calulateAPDP only once the guest's whole equipped set is stored, and
    -- calulateAPDP reads all four of it, so a loadout the decoder refuses must leave every projection
    -- standing on the set it was already derived from.
    local projected = { total_ap = combat.total_ap, attack_power = combat.attack_power,
        total_dp = combat.total_dp, resistances = combat.elemental_resistances }
    inventory.equipped_armor_id = combat.weapon_id
    local refused = PlayerCombat.refresh_from_inventory(combat, inventory, stats, nil)
    require_(not refused.ok, "the projection accepted a weapon in the armor slot")
    require_(combat.total_ap == projected.total_ap
        and combat.attack_power == projected.attack_power
        and combat.total_dp == projected.total_dp
        and combat.elemental_resistances == projected.resistances,
        "a refused loadout still re-projected the combat values")
    inventory.equipped_armor_id = armor_id

    -- bank09 $4428-$4430: a resisted projectile keeps power - (power >> 2).
    local reduced = ProjectileDamage.resolve(resisted.power, resisted.element, 0, combat.total_dp,
        combat.elemental_resistances, 0x80)
    require_(reduced.ok and reduced.element_resisted, "the selected armor does not resist it")
    local guest_effective = resisted.power - math.floor(resisted.power / 4)
    require_(reduced.raw_power == resisted.power and reduced.effective_power == guest_effective,
        string.format("a resisted projectile hit for %d, not the guest's %d", reduced.effective_power,
            guest_effective))
    require_(reduced.effective_power < plain_hit.effective_power,
        "the selected armor did not weaken the projectile through the shipping damage path")

    -- getEquippedElementalResistances 00:$3dd3-$3ddd ORs the armor's field with a duplicate read of
    -- the same field, so a helm that happens to carry one must not leak into the player's resistance.
    local helm = tables.equipment[combat.helm_id]
    if helm.bonus_mask ~= armor.bonus_mask then
        require_(combat.elemental_resistances == armor.bonus_mask,
            "the projection read the helm's resistance field")
    end
    return armor_id, armor.power, resisted.projectile_type, guest_effective
end

-- ------------------------------------------- 0135: the infliction window owns the application

-- One pass over a window, exactly as its owner drives it: tick, and on a drawn label insist the
-- status is still unapplied, insist a held button is not a dismissal, then press fresh. The owner's
-- boundary is applied here on completion, which is where PlayerStatusFlow.advance_window puts it.
local function run_window(mask, random_byte)
    local status = PlayerStatus.new()
    local window = StatusInfliction.new()
    local roll = PlayerStatus.resolve_infliction(mask, random_byte)
    require_(roll.ok and roll.inflicted ~= 0, "the infliction roll is not the guest's anded-random rule")
    local opened = window:begin(roll.inflicted, 0)
    require_(opened.ok and opened.started, "the infliction window did not open")
    require_(opened.sfx_id == 0x06, "the window's sound request is not the guest's playSFX($06)")
    -- $77af-$77c1 gives bit 4 (Fuji) its own immediate path and every lower status the window, so the
    -- window never carries that bit and never hands the status out before it has closed.
    require_(opened.status_mask == nil,
        "the infliction window handed the status out as it opened")
    local labels, ticks, dismissals, completion = {}, 0, 0, nil
    local held = 0
    for _ = 1, 1024 do
        local step = window:tick(held)
        require_(step.ok, step.error)
        ticks = ticks + 1
        if step.status_mask ~= nil then
            require_(step.completed,
                "the infliction window offered the status before it had closed")
        end
        if step.phase ~= StatusInfliction.IDLE then
            require_(step.blocks_gameplay, "the infliction window stopped blocking gameplay")
            require_(not status:has(roll.inflicted),
                "the status was applied while the infliction window was still open")
        end
        if step.label ~= nil and step.label ~= "" then labels[#labels + 1] = step.label end
        if step.phase == StatusInfliction.WAITING then
            -- $4814 windowWaitForAnyButton reads a fresh press, so a button still held from the
            -- previous dismissal and an idle frame both leave the window where it is.
            if held ~= 0 then
                require_(window:tick(held).phase == StatusInfliction.WAITING,
                    "a button held from the previous dismissal advanced the infliction window")
                held = 0
            end
            require_(window:tick(0).phase == StatusInfliction.WAITING,
                "an idle frame advanced the infliction window")
            dismissals = dismissals + 1
            require_(window:tick(Input.A).phase == StatusInfliction.SCANNING,
                "a fresh dismissal did not advance the infliction window")
            held = Input.A
        end
        if step.completed then
            require_(not status:has(roll.inflicted),
                "the status was already applied when the infliction window closed")
            completion = step
            break
        end
    end
    require_(completion, "the infliction window never reached its close")
    require_(window:is_active() == false, "a closed infliction window still reports itself active")
    require_(completion.status_mask == roll.inflicted,
        "the window completed with a mask the guest's roll did not produce")
    require_(ticks < 1024, "the infliction window never closed")
    -- $7827-$7857: the application is the window's own transaction, and it happens after the close.
    local applied = status:inflict(completion.status_mask)
    require_(applied.ok and status:has(completion.status_mask),
        "the guest's post-window application did not take the status")
    return roll.inflicted, labels, dismissals, completion, status
end

-- The guest ands a random byte with its own nibble swap, so which statuses a roll can produce
-- depends on that byte. These are the smallest bytes the production roll turns into each status on
-- its own, found through the rule itself rather than written down as a fixture.
local function random_byte_for(status_mask)
    for candidate = 0, 0xFF do
        local roll = PlayerStatus.resolve_infliction(status_mask, candidate)
        if roll.ok and roll.inflicted == status_mask then return candidate end
    end
    require_(false, string.format("the guest's roll cannot inflict $%02x on its own", status_mask))
end

local function check_infliction_window()
    -- giveStatusEffect $77bf-$77c1 branches on bit 4 before it opens anything: Fuji takes the
    -- immediate startStatusEffectAfterWindow path, so it never belongs to the window's transaction.
    local refused = StatusInfliction.new()
    require_(not refused:begin(PlayerStatus.EFFECT_MASK, 0).ok,
        "the infliction window accepted a status the guest applies without one")
    require_(refused:begin(PlayerStatus.CLEARABLE_MASK, 0).ok,
        "the infliction window refused the guest's own four lower statuses")

    -- $77f1-$781d rotates the nibble-swapped mask from bit 7 down, so Moog is drawn first and Pois
    -- last; $782d-$7837 selects $12 under Moog and $1e otherwise.
    local moogled, moogle_labels, moogle_dismissals, moogled_result = run_window(PlayerStatus.MOOGLE,
        random_byte_for(PlayerStatus.MOOGLE))
    require_(moogled == PlayerStatus.MOOGLE, "the Moog roll is not the guest's anded-random rule")
    require_(moogle_labels[1] == StatusInfliction.STATUS_LABELS[3],
        "the infliction window's first label is not the Moog bit 7 the rotation reaches first")
    require_(#moogle_labels == 1 and moogle_dismissals == 1,
        "a single status did not draw exactly one label behind exactly one dismissal")
    require_(moogled_result.music_id == 0x12, "the Moog window did not select the guest's music $12")

    local poisoned, poison_labels, _, poisoned_result = run_window(PlayerStatus.POISON,
        random_byte_for(PlayerStatus.POISON))
    require_(poisoned == PlayerStatus.POISON, "the poison roll is not the guest's anded-random rule")
    require_(#poison_labels == 1,
        "the poison window drew more than the one label its single status bit reaches")
    require_(poison_labels[1] == StatusInfliction.STATUS_LABELS[0],
        "the poison window's label is not the Pois bit 4 the rotation reaches last")
    require_(poisoned_result.music_id == 0x1E,
        "a window without Moog did not select the guest's music $1e")

    -- Every lower status the guest's nibble swap can rotate into the window, in the rotation's order.
    local order = {}
    for _, status_flag in ipairs({ PlayerStatus.MOOGLE, PlayerStatus.STONE, PlayerStatus.DARK,
        PlayerStatus.POISON }) do
        local _, labels, dismissals = run_window(status_flag, random_byte_for(status_flag))
        require_(#labels == 1 and dismissals == 1,
            string.format("a single $%02x status drew %d labels behind %d dismissals", status_flag,
                #labels, dismissals))
        order[#order + 1] = labels[1]
    end
    require_(table.concat(order, ",") == "Moog,Ston,Dark,Pois",
        "the infliction window's label order is not the guest's bit 7-to-4 rotation")

    -- Two statuses in one window: both labels are drawn, each behind its own dismissal, and neither
    -- reaches the player until the window has closed.
    local both = PlayerStatus.MOOGLE + PlayerStatus.POISON
    local inflicted, labels, dismissals, completion = run_window(both, random_byte_for(both))
    require_(inflicted == both, "the two-status roll is not the guest's anded-random rule")
    require_(#labels == 2 and dismissals == 2,
        string.format("a two-status window drew %d labels behind %d dismissals", #labels, dismissals))
    require_(labels[1] == StatusInfliction.STATUS_LABELS[3]
        and labels[2] == StatusInfliction.STATUS_LABELS[0],
        "a two-status window did not draw Moog then Pois")
    require_(completion.music_id == 0x12,
        "a Moog-bearing window did not select the guest's music $12")

    -- The status owner is never reached early: an open window leaves it clean, and the application
    -- belongs to the owner's boundary after the close.
    local status = PlayerStatus.new()
    local window = StatusInfliction.new()
    require_(window:begin(PlayerStatus.STONE, 0).ok, "the stone window did not open")
    for _ = 1, 4 do
        window:tick(0)
        require_(not status:has(PlayerStatus.STONE),
            "the status owner was reached before the infliction window closed")
    end
    window:reset()
    require_(not status:has(PlayerStatus.STONE), "resetting the infliction window applied its status")
    return inflicted, #labels
end

function Selftest.run()
    local rom = read_rom()
    check_oam_x_flip(rom)
    check_selection_reprojection(rom)
    check_infliction_window()
    return true
end

return Selftest