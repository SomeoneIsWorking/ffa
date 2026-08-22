// Offscreen SDL_GPU texture downloads, with exact blocking and non-stalling pipelined policies.
#pragma once

#include <array>
#include <cstdint>
#include <span>
#include <string>
#include <string_view>
#include <vector>

struct SDL_GPUDevice;
struct SDL_GPUFence;
struct SDL_GPUTexture;
struct SDL_GPUTransferBuffer;

namespace ffa::render {

class GpuReadback {
  public:
    enum class Mode : std::uint8_t { kBlocking, kPipelined };

    static constexpr std::uint64_t kFenceTimeoutMs = 2000;

    ~GpuReadback();

    GpuReadback()                              = default;
    GpuReadback(const GpuReadback&)            = delete;
    GpuReadback& operator=(const GpuReadback&) = delete;

    bool init(SDL_GPUDevice* device, int width, int height, Mode mode, std::string& error);
    void reset();

    // Blocking mode returns the submitted frame. Pipelined mode returns immediately with the
    // newest completed frame, retaining the previous pixels when all three slots remain in flight.
    bool download(SDL_GPUTexture* texture, std::string& error);

    std::span<const std::uint32_t> pixels() const { return pixels_; }
    std::string_view device_fault() const { return device_fault_; }

  private:
    struct Slot {
        SDL_GPUTransferBuffer* transfer = nullptr;
        SDL_GPUFence* fence             = nullptr;
        std::uint64_t submitted_ms      = 0;
    };

    static constexpr std::size_t kSlotCount = 3;

    bool download_blocking(SDL_GPUTexture* texture, std::string& error);
    bool download_pipelined(SDL_GPUTexture* texture, std::string& error);
    bool collect(std::size_t index, std::string& error);
    void fault(std::string_view where, std::string& error);

    SDL_GPUDevice* device_ = nullptr;
    int width_ = 0, height_ = 0;
    Mode mode_ = Mode::kBlocking;
    std::vector<std::uint32_t> pixels_;
    std::array<Slot, kSlotCount> slots_{};
    std::size_t next_slot_ = 0;
    std::string device_fault_;
};

} // namespace ffa::render
