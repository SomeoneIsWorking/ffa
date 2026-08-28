#include "app/player_input.h"

#include <SDL3/SDL.h>

namespace ffa::app {
namespace {

bool held(const bool* keys, SDL_Scancode first, SDL_Scancode second) { return keys[first] || keys[second]; }

} // namespace

PlayerInput poll_player_input() {
    const bool* keys = SDL_GetKeyboardState(nullptr);
    PlayerInput input{
        .right  = held(keys, SDL_SCANCODE_RIGHT, SDL_SCANCODE_D),
        .left   = held(keys, SDL_SCANCODE_LEFT, SDL_SCANCODE_A),
        .up     = held(keys, SDL_SCANCODE_UP, SDL_SCANCODE_W),
        .down   = held(keys, SDL_SCANCODE_DOWN, SDL_SCANCODE_S),
        .a      = held(keys, SDL_SCANCODE_Z, SDL_SCANCODE_RETURN),
        .b      = held(keys, SDL_SCANCODE_X, SDL_SCANCODE_BACKSPACE),
        .select = keys[SDL_SCANCODE_RSHIFT],
        .start  = held(keys, SDL_SCANCODE_LSHIFT, SDL_SCANCODE_SPACE),
    };

    int count = 0;
    if (SDL_JoystickID* pads = SDL_GetGamepads(&count)) {
        if (count > 0) {
            if (SDL_Gamepad* pad = SDL_GetGamepadFromID(pads[0])) {
                input.up |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_DPAD_UP);
                input.down |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_DPAD_DOWN);
                input.left |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_DPAD_LEFT);
                input.right |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_DPAD_RIGHT);
                input.a |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_SOUTH);
                input.b |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_EAST);
                input.select |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_BACK);
                input.start |= SDL_GetGamepadButton(pad, SDL_GAMEPAD_BUTTON_START);
            }
        }
        SDL_free(pads);
    }
    return input;
}

} // namespace ffa::app
