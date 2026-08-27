// Authored metric heights for the global FFA plateau components.
#pragma once

#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

namespace ffa::world {

struct PlateauHeightAnchor {
    int x        = 0;
    int z        = 0;
    float height = 0.0f;

    bool operator==(const PlateauHeightAnchor&) const = default;
};

bool parse_plateau_height_calibrations(std::string_view text, std::vector<PlateauHeightAnchor>& anchors,
                                       std::string& error);
bool load_plateau_height_calibrations(const std::filesystem::path& path, std::vector<PlateauHeightAnchor>& anchors,
                                      std::string& error);

} // namespace ffa::world
