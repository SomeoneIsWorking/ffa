#pragma once

#include <RmlUi/Core/RenderInterface.h>

struct SDL_Renderer;
struct SDL_Texture;

namespace ffa::app {

// RmlUi's geometry adapter for the SDL_Renderer already used by Window. It intentionally supports
// generated textures only (fonts and form controls); UI documents that request image files fail to
// load them instead of silently acquiring a second image-decoding dependency.
class RmlRenderer final : public Rml::RenderInterface {
  public:
    explicit RmlRenderer(SDL_Renderer* renderer);

    Rml::CompiledGeometryHandle CompileGeometry(Rml::Span<const Rml::Vertex> vertices,
                                                Rml::Span<const int> indices) override;
    void ReleaseGeometry(Rml::CompiledGeometryHandle geometry) override;
    void RenderGeometry(Rml::CompiledGeometryHandle geometry, Rml::Vector2f translation,
                        Rml::TextureHandle texture) override;
    Rml::TextureHandle LoadTexture(Rml::Vector2i& dimensions, const Rml::String& source) override;
    Rml::TextureHandle GenerateTexture(Rml::Span<const Rml::byte> source, Rml::Vector2i dimensions) override;
    void ReleaseTexture(Rml::TextureHandle texture) override;
    void EnableScissorRegion(bool enable) override;
    void SetScissorRegion(Rml::Rectanglei region) override;

  private:
    struct Geometry;
    SDL_Renderer* renderer_ = nullptr;
    int scissor_[4]{};
    bool scissor_enabled_ = false;
};

} // namespace ffa::app
