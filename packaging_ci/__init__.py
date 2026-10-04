"""Packaging and release owners for the native FFA LÖVE2D product.

Three cohesive owners, composed by the entry points:

- :mod:`packaging_ci.engine` locates or builds the maintained LÖVE fork binary that
  hosts the product. It is the only module that knows how the engine is obtained.
- :mod:`packaging_ci.manifest` decides which files belong in a shipped game
  directory and refuses any file that carries game content.
- :mod:`packaging_ci.package` writes one verified artifact per shipping platform,
  and :mod:`packaging_ci.verify_package` re-reads that artifact and proves its
  contents instead of trusting the writer.

No game content is ever staged: the base ROM, the DX patch and ``data/generated``
stay out of every artifact, and the manifests fail loudly if one appears.
"""

from __future__ import annotations