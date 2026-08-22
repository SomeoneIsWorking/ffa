#include "render/diorama.h"

#include <SDL3/SDL.h>

#include <algorithm>

#include "lucent/log.h"
#include "render/terrain_texture_upload.h"

namespace ffa::render {

void Diorama::update_world_chunk_visuals(float origin_x, float origin_z, std::span<const std::uint8_t> index_atlas,
                                         std::span<const float> palette_rgb) {
    if (lost_) return;
    const auto found = std::ranges::find_if(
        terrain_, [&](const TerrainGpu& chunk) { return chunk.origin_x == origin_x && chunk.origin_z == origin_z; });
    if (found == terrain_.end()) {
        lucent::error("render", "active room ({},{}) is absent from the streamed GPU world", origin_x, origin_z);
        return;
    }
    if (index_atlas.size() != static_cast<std::size_t>(kBgAtlasW) * kBgAtlasH) {
        lucent::error("render", "active room atlas is {} pixels, expected {}", index_atlas.size(),
                      kBgAtlasW * kBgAtlasH);
        return;
    }
    if (!std::ranges::equal(index_atlas, found->atlas_pixels)) {
        const TerrainTextureUploadResult result =
            upload_terrain_texture(device_, found->atlas, index_atlas, kBgAtlasW, kBgAtlasH);
        if (result == TerrainTextureUploadResult::kAcquireFailure) {
            latch_device_lost("active terrain texture acquire");
            return;
        }
        if (result == TerrainTextureUploadResult::kSubmitFailure) {
            latch_device_lost("active terrain texture submit");
            return;
        }
        if (result == TerrainTextureUploadResult::kAllocationFailure) {
            lucent::error("render", "active terrain texture allocation failed: {}", SDL_GetError());
            return;
        }
        found->atlas_pixels.assign(index_atlas.begin(), index_atlas.end());
    }
    resolve_terrain_palette(found->palette, palette_rgb);
}

} // namespace ffa::render
