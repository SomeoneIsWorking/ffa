-- vendorInventories 02:64EA: seventeen vendors, each a two-byte vendor number (unused by code) and seven
-- (stock byte, $0A) pairs; $FF is an empty entry. call_02_55c6 stores stock byte + 1, so a vendor's
-- buy ID indexes itemDataTable 02:5E5A one-based, running on into equipmentDataTable 02:61EA from $3A.
local VendorInventories = {}

VendorInventories.CPU_ADDRESS = 0x64EA
VendorInventories.FILE_OFFSET = 0xA4EA
VendorInventories.VENDOR_COUNT = 17
VendorInventories.RECORD_BYTES = 0x10
VendorInventories.ENTRY_COUNT = 7
VendorInventories.EMPTY_STOCK = 0xFF

function VendorInventories.decode(rom)
    local table_end = VendorInventories.FILE_OFFSET + VendorInventories.RECORD_BYTES * VendorInventories.VENDOR_COUNT
    if type(rom) ~= "string" or table_end > #rom then
        return nil, string.format("ROM has %d bytes; vendorInventories needs bytes $%x..$%x",
            type(rom) == "string" and #rom or 0, VendorInventories.FILE_OFFSET, table_end - 1)
    end
    local vendors = {}
    for vendor = 0, VendorInventories.VENDOR_COUNT - 1 do
        local offset = VendorInventories.FILE_OFFSET + vendor * VendorInventories.RECORD_BYTES
        if rom:byte(offset + 1) ~= vendor or rom:byte(offset + 2) ~= vendor then
            return nil, string.format("vendorInventories record %d does not carry its vendor number", vendor)
        end
        local buy_ids = {}
        for entry = 1, VendorInventories.ENTRY_COUNT do
            local stock = rom:byte(offset + 1 + entry * 2)
            buy_ids[entry] = stock == VendorInventories.EMPTY_STOCK and 0 or stock + 1
        end
        vendors[vendor] = buy_ids
    end
    return vendors
end

return VendorInventories
