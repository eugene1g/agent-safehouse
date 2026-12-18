#!/usr/bin/env bats
# bats file_tags=suite:policy

load ../../test_helper.bash

# Audio is the playback-only subset of the microphone integration: the CoreAudio
# mach lookups needed to start an output queue, with no capture devices or TCC.

@test "[POLICY-ONLY] default profile omits the audio source and the audio registrar lookup" {
  local profile

  profile="$(safehouse_profile)"

  sft_assert_omits_source "$profile" "55-integrations-optional/audio.sb"
  sft_assert_not_contains "$profile" '"com.apple.audio.AudioComponentRegistrar"'
}

@test "[POLICY-ONLY] enable=audio includes its optional profile source without GUI or microphone dependencies" {
  local profile

  profile="$(safehouse_profile --enable=audio)"

  sft_assert_includes_source "$profile" "55-integrations-optional/audio.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/microphone.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/macos-gui.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/electron.sb"
}

@test "[POLICY-ONLY] enable=audio grants the playback lookups but no microphone capture access" {
  local profile

  profile="$(safehouse_profile --enable=audio)"

  sft_assert_contains "$profile" '"com.apple.audio.AudioComponentRegistrar"'
  sft_assert_contains "$profile" '"com.apple.audio.audiohald"'
  sft_assert_not_contains "$profile" "(allow device-microphone)"
  sft_assert_not_contains "$profile" '"IOAudioEngineUserClient"'
  sft_assert_not_contains "$profile" '"com.apple.tccd"'
}

@test "[POLICY-ONLY] enable=microphone still works without audio and keeps its registrar lookup" {
  local profile

  profile="$(safehouse_profile --enable=microphone)"

  sft_assert_includes_source "$profile" "55-integrations-optional/microphone.sb"
  sft_assert_omits_source "$profile" "55-integrations-optional/audio.sb"
  sft_assert_contains "$profile" '"com.apple.audio.AudioComponentRegistrar"'
}

# Playback is exercised with `afplay -v 0` (muted, still opens an output queue),
# so the test is silent. Without the lookups afplay exits non-zero.
@test "[EXECUTION] afplay plays under enable=audio but fails without it" {
  local sound="/System/Library/Sounds/Ping.aiff"

  sft_require_cmd_or_skip afplay
  [[ -f "$sound" ]] || skip "missing $sound"

  # Skip on hosts without a usable output device (e.g. headless CI).
  /usr/bin/afplay -v 0 "$sound" >/dev/null 2>&1 || skip "afplay cannot play outside the sandbox"

  safehouse_denied -- /usr/bin/afplay -v 0 "$sound"
  safehouse_denied --enable=macos-gui,gpu -- /usr/bin/afplay -v 0 "$sound"

  safehouse_ok --enable=audio -- /usr/bin/afplay -v 0 "$sound"
}
