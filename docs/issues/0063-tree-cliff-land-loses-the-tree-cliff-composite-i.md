---
id: 63
title: Tree / Cliff / Land loses the tree-cliff composite in live play
status: resolved
symptom: A detected Tree / Cliff / Land column renders Tree / empty grass-capped cliff / Land instead of retaining the tree on the collapsed cliff cell.
tags: render,patterns,cliff,tree,assets,tests
created: 2026-08-22
updated: 2026-08-22
---

## Root cause

Three faults masked each other. The pattern emitted a same-cell tree prop but hardcoded the cliff cap to metatile $00, so the collapsed footprint still looked empty. The live hot-reload path then replaced the 15-model startup library with only four exact-room model names, discarding every pattern-only model. Finally, the focused test moved the cliff model out of its fixture and accepted at least two drawn models while the mesh counter counted zero-face requests as drawn.

## Fix

A detected tree now supplies the collapsed cliff top metatile and retains its level-one same-cell prop. SceneAssets::required_model_names is the single source for startup and reload. Model counters increment only after faces are emitted. The focused test requires exactly the original tree, cliff, and tree-on-cliff prop, real cliff faces, and model vertices in both cells; the app test requires exact-room and pattern-only names in the shared set.

## Evidence

The full Clang verifier passes 19/19 tests and 16/16 binary selfchecks. The default launcher reaches Wayland/Vulkan, keeps all 15 models loaded with no four-model replacement, and exits cleanly after the bounded smoke run. A real DX render of map $00 room (5,6) shows tree artwork and the conifer model on the collapsed cliff cells.

## Falsifier

Any Tree / Cliff / Land column has a $00 cap, lacks model geometry in the cliff cell, or live reload resolves fewer pattern models than startup.
