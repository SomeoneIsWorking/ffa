#include "app/rml_renderer.h"

#include <SDL3/SDL.h>

#include <algorithm>
#include <print>
#include <vector>

namespace ffa::app {

struct RmlRenderer::Geometry {
    std::vector<Rml::Vertex> vertices;
    std::vector<int> indices;
};

RmlRenderer::RmlRenderer(SDL_Renderer* renderer) : renderer_(renderer) {}

Rml::CompiledGeometryHandle RmlRenderer::CompileGeometry(Rml::Span<const Rml::Vertex> vertices,
                                                         Rml::Span<const int> indices) {
    auto* geometry = new Geometry;
    geometry->vertices.assign(vertices.begin(), vertices.end());
    geometry->indices.assign(indices.begin(), indices.end());
    return reinterpret_cast<Rml::CompiledGeometryHandle>(geometry);
}

void RmlRenderer::ReleaseGeometry(Rml::CompiledGeometryHandle handle) { delete reinterpret_cast<Geometry*>(handle); }

void RmlRenderer::RenderGeometry(Rml::CompiledGeometryHandle handle, Rml::Vector2f translation,
                                 Rml::TextureHandle texture) {
    const auto* geometry = reinterpret_cast<const Geometry*>(handle);
    std::vector<SDL_Vertex> vertices;
    vertices.reserve(geometry->vertices.size());
    for (const auto& in : geometry->vertices) {
        const auto& colour = in.colour;
        vertices.push_back({{in.position.x + translation.x, in.position.y + translation.y},
                            {colour.red / 255.0f, colour.green / 255.0f, colour.blue / 255.0f, colour.alpha / 255.0f},
                            {in.tex_coord.x, in.tex_coord.y}});
    }
    SDL_RenderGeometry(renderer_, reinterpret_cast<SDL_Texture*>(texture), vertices.data(),
                       static_cast<int>(vertices.size()), geometry->indices.data(),
                       static_cast<int>(geometry->indices.size()));
}

Rml::TextureHandle RmlRenderer::LoadTexture(Rml::Vector2i&, const Rml::String&) { return {}; }

Rml::TextureHandle RmlRenderer::GenerateTexture(Rml::Span<const Rml::byte> source, Rml::Vector2i dimensions) {
    SDL_Surface* surface = SDL_CreateSurfaceFrom(dimensions.x, dimensions.y, SDL_PIXELFORMAT_RGBA32,
                                                 const_cast<Rml::byte*>(source.data()), dimensions.x * 4);
    if (!surface) return {};
    SDL_Texture* texture = SDL_CreateTextureFromSurface(renderer_, surface);
    SDL_DestroySurface(surface);
    if (!texture) return {};
    const SDL_BlendMode blend =
        SDL_ComposeCustomBlendMode(SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_ONE_MINUS_SRC_ALPHA, SDL_BLENDOPERATION_ADD,
                                   SDL_BLENDFACTOR_ONE, SDL_BLENDFACTOR_ONE_MINUS_SRC_ALPHA, SDL_BLENDOPERATION_ADD);
    SDL_SetTextureBlendMode(texture, blend);
    return reinterpret_cast<Rml::TextureHandle>(texture);
}

void RmlRenderer::ReleaseTexture(Rml::TextureHandle texture) {
    SDL_DestroyTexture(reinterpret_cast<SDL_Texture*>(texture));
}

void RmlRenderer::EnableScissorRegion(bool enable) {
    scissor_enabled_ = enable;
    const SDL_Rect rect{scissor_[0], scissor_[1], scissor_[2], scissor_[3]};
    SDL_SetRenderClipRect(renderer_, enable ? &rect : nullptr);
}

void RmlRenderer::SetScissorRegion(Rml::Rectanglei region) {
    scissor_[0] = region.Left();
    scissor_[1] = region.Top();
    scissor_[2] = region.Width();
    scissor_[3] = region.Height();
    if (scissor_enabled_) {
        const SDL_Rect rect{scissor_[0], scissor_[1], scissor_[2], scissor_[3]};
        SDL_SetRenderClipRect(renderer_, &rect);
    }
}

} // namespace ffa::app
