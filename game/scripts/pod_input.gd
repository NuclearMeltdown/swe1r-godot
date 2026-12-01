class_name PodInput
extends RefCounted
## One frame of driver input, filled by a player or an AI controller.

var throttle := 0.0     # 0..1
var brake := 0.0        # 0..1
var analog_throttle := false  # swrScore.flag bit 8: the throttle comes from a deflected analog axis
var steer := 0.0        # -1 left .. 1 right
var boost := false
var repair := false
var taunt := false
var slide := false
var nose_down := false
var pitch := 0.0        # -1 nose up (glide) .. 1 nose down; 0 = take nose_down
var roll := 0           # manual tilt buttons: -1 left, 1 right, 0 none or both
