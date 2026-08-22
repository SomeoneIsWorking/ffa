#include "render/gpu_readback.h"

#include <cstring>
#include <format>

#include <SDL3/SDL.h>

namespace ffa::render {

GpuReadback::~GpuReadback() { reset(); }

bool GpuReadback::init(SDL_GPUDevice* device, int width, int height, Mode mode, std::string& error) {
    reset();
    device_ = device;
    width_  = width;
    height_ = height;
    mode_   = mode;
    if (mode_ != Mode::kPipelined) return true;

    SDL_GPUTransferBufferCreateInfo info{};
    info.usage = SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD;
    info.size  = static_cast<Uint32>(width_) * height_ * sizeof(std::uint32_t);
    for (Slot& slot : slots_) {
        slot.transfer = SDL_CreateGPUTransferBuffer(device_, &info);
        if (!slot.transfer) {
            error = std::format("could not create pipelined readback buffer: {}", SDL_GetError());
            reset();
            return false;
        }
    }
    return true;
}

void GpuReadback::reset() {
    if (device_) {
        for (Slot& slot : slots_) {
            if (slot.fence) SDL_ReleaseGPUFence(device_, slot.fence);
            if (slot.transfer) SDL_ReleaseGPUTransferBuffer(device_, slot.transfer);
            slot = {};
        }
    }
    device_ = nullptr;
    width_ = height_ = 0;
    next_slot_       = 0;
    pixels_.clear();
    device_fault_.clear();
}

void GpuReadback::fault(std::string_view where, std::string& error) {
    device_fault_ = where;
    error         = std::format("{}: {}", where, SDL_GetError());
}

bool GpuReadback::download(SDL_GPUTexture* texture, std::string& error) {
    device_fault_.clear();
    return mode_ == Mode::kPipelined ? download_pipelined(texture, error) : download_blocking(texture, error);
}

bool GpuReadback::download_blocking(SDL_GPUTexture* texture, std::string& error) {
    const Uint32 bytes = static_cast<Uint32>(width_) * height_ * sizeof(std::uint32_t);
    SDL_GPUTransferBufferCreateInfo info{};
    info.usage                      = SDL_GPU_TRANSFERBUFFERUSAGE_DOWNLOAD;
    info.size                       = bytes;
    SDL_GPUTransferBuffer* transfer = SDL_CreateGPUTransferBuffer(device_, &info);
    if (!transfer) {
        error = std::format("could not create readback buffer: {}", SDL_GetError());
        return false;
    }

    SDL_GPUCommandBuffer* command = SDL_AcquireGPUCommandBuffer(device_);
    if (!command) {
        fault("read_back acquire", error);
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(command);
    SDL_GPUTextureRegion region{};
    region.texture = texture;
    region.w       = static_cast<Uint32>(width_);
    region.h       = static_cast<Uint32>(height_);
    region.d       = 1;
    SDL_GPUTextureTransferInfo destination{};
    destination.transfer_buffer = transfer;
    SDL_DownloadFromGPUTexture(copy, &region, &destination);
    SDL_EndGPUCopyPass(copy);

    SDL_GPUFence* fence = SDL_SubmitGPUCommandBufferAndAcquireFence(command);
    if (!fence) {
        fault("read_back submit", error);
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    const std::uint64_t deadline = SDL_GetTicks() + kFenceTimeoutMs;
    while (!SDL_QueryGPUFence(device_, fence)) {
        if (SDL_GetTicks() > deadline) {
            SDL_SetError("fence did not signal within %llu ms", static_cast<unsigned long long>(kFenceTimeoutMs));
            fault("read_back fence wait", error);
            SDL_ReleaseGPUFence(device_, fence);
            SDL_ReleaseGPUTransferBuffer(device_, transfer);
            return false;
        }
        SDL_Delay(1);
    }
    SDL_ReleaseGPUFence(device_, fence);

    void* source = SDL_MapGPUTransferBuffer(device_, transfer, false);
    if (!source) {
        error = std::format("could not map readback buffer: {}", SDL_GetError());
        SDL_ReleaseGPUTransferBuffer(device_, transfer);
        return false;
    }
    pixels_.resize(static_cast<std::size_t>(width_) * height_);
    std::memcpy(pixels_.data(), source, bytes);
    SDL_UnmapGPUTransferBuffer(device_, transfer);
    SDL_ReleaseGPUTransferBuffer(device_, transfer);
    return true;
}

bool GpuReadback::collect(std::size_t index, std::string& error) {
    Slot& slot = slots_[index];
    if (!slot.fence) return true;
    if (!SDL_QueryGPUFence(device_, slot.fence)) {
        if (SDL_GetTicks() - slot.submitted_ms <= kFenceTimeoutMs) return true;
        SDL_SetError("pipelined readback fence did not signal within %llu ms",
                     static_cast<unsigned long long>(kFenceTimeoutMs));
        fault("pipelined read_back fence", error);
        return false;
    }

    void* source = SDL_MapGPUTransferBuffer(device_, slot.transfer, false);
    if (!source) {
        error = std::format("could not map pipelined readback buffer: {}", SDL_GetError());
        return false;
    }
    const std::size_t bytes = static_cast<std::size_t>(width_) * height_ * sizeof(std::uint32_t);
    pixels_.resize(static_cast<std::size_t>(width_) * height_);
    std::memcpy(pixels_.data(), source, bytes);
    SDL_UnmapGPUTransferBuffer(device_, slot.transfer);
    SDL_ReleaseGPUFence(device_, slot.fence);
    slot.fence        = nullptr;
    slot.submitted_ms = 0;
    return true;
}

bool GpuReadback::download_pipelined(SDL_GPUTexture* texture, std::string& error) {
    for (std::size_t i = 0; i < slots_.size(); ++i) {
        if (!collect(i, error)) return false;
    }

    std::size_t free_slot = slots_.size();
    for (std::size_t offset = 0; offset < slots_.size(); ++offset) {
        const std::size_t index = (next_slot_ + offset) % slots_.size();
        if (!slots_[index].fence) {
            free_slot = index;
            break;
        }
    }
    if (free_slot == slots_.size()) return true;

    Slot& slot                    = slots_[free_slot];
    SDL_GPUCommandBuffer* command = SDL_AcquireGPUCommandBuffer(device_);
    if (!command) {
        fault("pipelined read_back acquire", error);
        return false;
    }
    SDL_GPUCopyPass* copy = SDL_BeginGPUCopyPass(command);
    SDL_GPUTextureRegion region{};
    region.texture = texture;
    region.w       = static_cast<Uint32>(width_);
    region.h       = static_cast<Uint32>(height_);
    region.d       = 1;
    SDL_GPUTextureTransferInfo destination{};
    destination.transfer_buffer = slot.transfer;
    SDL_DownloadFromGPUTexture(copy, &region, &destination);
    SDL_EndGPUCopyPass(copy);

    slot.fence = SDL_SubmitGPUCommandBufferAndAcquireFence(command);
    if (!slot.fence) {
        fault("pipelined read_back submit", error);
        return false;
    }
    slot.submitted_ms = SDL_GetTicks();
    next_slot_        = (free_slot + 1) % slots_.size();
    return true;
}

} // namespace ffa::render
