/*
 * SPDX-License-Identifier: MIT
 *
 * Playkind: tell the server when the head is stroked or the robot is shaken, so the care game
 * can count a stroke and Robo can mention it. Only during a conversation (the server is not
 * connected in idle), one report per stroke and per shake, at most every 4 seconds. The robot's
 * own reaction (hearts, the IMU modifier) stays as it is.
 */
#include "hal.h"
#include "board/hal_bridge.h"
#include <mooncake_log.h>

static const std::string_view _tag = "HAL-Events";
static constexpr uint32_t kReportGapMs = 4000;

void Hal::playkind_events_init()
{
    mclog::tagInfo(_tag, "init");

    static bool stroking         = false;
    static uint32_t last_pet_ms  = 0;
    static uint32_t last_shake_ms = 0;

    onHeadPetGesture.connect([this](HeadPetGesture gesture) {
        if (gesture == HeadPetGesture::SwipeForward || gesture == HeadPetGesture::SwipeBackward) {
            stroking = true;
            return;
        }
        if (gesture != HeadPetGesture::Release || !stroking) {
            return;
        }
        stroking     = false;
        uint32_t now = millis();
        if (last_pet_ms != 0 && now - last_pet_ms < kReportGapMs) {
            return;
        }
        last_pet_ms = now;
        hal_bridge::report_to_server("pet");
    });

    onImuMotionEvent.connect([this](ImuMotionEvent event) {
        if (event != ImuMotionEvent::Shake) {
            return;
        }
        uint32_t now = millis();
        if (last_shake_ms != 0 && now - last_shake_ms < kReportGapMs) {
            return;
        }
        last_shake_ms = now;
        hal_bridge::report_to_server("shake");
    });
}
