---
id: 2
title: std::println is not available — 'only available from C++23 onwards'
status: resolved
symptom: error: 'println' is not a member of 'std'
tags: build,cxx
created: 2026-08-06
updated: 2026-08-06
---

**Cause:** the project was configured for C++20; `std::print`/`std::println` are C++23.

**Fix:** `CMAKE_CXX_STANDARD 23` in CMakeLists.txt. GCC 16.1 (the compiler here) supports it fully. The project therefore requires GCC 16 / Clang 20 or newer — recorded in the README.

Rejected alternative: dropping back to printf/iostream. The formatting library is already a dependency via std::format and lucent, and mixing output mechanisms is exactly what the one-logger rule forbids.
