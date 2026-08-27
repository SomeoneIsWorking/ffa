#include "world/cliff_height_calibration.h"

#include <cmath>
#include <fstream>
#include <set>
#include <sstream>

namespace ffa::world {

bool parse_plateau_height_calibrations(std::string_view text, std::vector<PlateauHeightAnchor>& anchors,
                                       std::string& error) {
    anchors.clear();
    std::istringstream input{std::string(text)};
    std::string line;
    int line_number = 0;
    std::set<std::pair<int, int>> coordinates;
    while (std::getline(input, line)) {
        ++line_number;
        if (const std::size_t comment = line.find('#'); comment != std::string::npos) line.resize(comment);
        std::istringstream record(line);
        std::string kind;
        if (!(record >> kind)) continue;
        PlateauHeightAnchor anchor;
        std::string trailing;
        if (kind != "plateau" || !(record >> anchor.x >> anchor.z >> anchor.height) || record >> trailing) {
            error = "plateau height calibration line " + std::to_string(line_number) + " must be: plateau X Z HEIGHT";
            return false;
        }
        if (anchor.x < 0 || anchor.z < 0 || !std::isfinite(anchor.height) || anchor.height <= 0.0f) {
            error = "plateau height calibration line " + std::to_string(line_number) +
                    " needs non-negative coordinates and a positive finite height";
            return false;
        }
        if (!coordinates.emplace(anchor.x, anchor.z).second) {
            error = "plateau height calibration line " + std::to_string(line_number) + " duplicates coordinate (" +
                    std::to_string(anchor.x) + "," + std::to_string(anchor.z) + ")";
            return false;
        }
        anchors.push_back(anchor);
    }
    if (!anchors.empty()) return true;
    error = "plateau height calibration contains no plateau records";
    return false;
}

bool load_plateau_height_calibrations(const std::filesystem::path& path, std::vector<PlateauHeightAnchor>& anchors,
                                      std::string& error) {
    std::ifstream source(path);
    if (!source) {
        error = "cannot open plateau height calibration " + path.string();
        return false;
    }
    std::ostringstream contents;
    contents << source.rdbuf();
    if (!source.good() && !source.eof()) {
        error = "cannot read plateau height calibration " + path.string();
        return false;
    }
    if (parse_plateau_height_calibrations(contents.str(), anchors, error)) return true;
    error = path.string() + ": " + error;
    return false;
}

} // namespace ffa::world
