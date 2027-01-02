#!/bin/sh
# Cold time-to-ride through scripts/throttle-proxy.mjs: launches the built app with an empty tile cache and no bundled
# level, on the mock, streaming from the proxy, and prints how long the route's files took and what the link carried.
# usage: scripts/measure-time-to-ride.sh <Zephyr.app> [route id] [proxy url] [runs]
set -e
app=${1:?Zephyr.app}
route=${2:-polder-loop}
proxy=${3:-http://localhost:8788}
runs=${4:-1}
for i in $(seq "$runs"); do
  cache=$(mktemp -d /tmp/zephyr-cold.XXXXXX)
  out=$(mktemp /tmp/zephyr-ttr.XXXXXX)
  curl -s "$proxy/__stats" >/dev/null
  /usr/bin/log stream --level info --style compact --predicate 'subsystem == "dev.houwert.zephyr" AND eventMessage CONTAINS "on the device in"' >"$out" 2>&1 &
  logger=$!
  sleep 1
  started=$(date +%s)
  "$app/Contents/MacOS/Zephyr" -ZephyrMock YES -ZephyrWorldServer "$proxy" -ZephyrWorldBundle NO -ZephyrWorldCache "$cache" \
    -ZephyrRoute "$route" -ZephyrRidesFullScreen NO >/dev/null 2>&1 &
  pid=$!
  until grep -q "files on the device in [0-9]" "$out" || [ $(($(date +%s) - started)) -gt 400 ]; do sleep 0.5; done
  kill "$pid" "$logger" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  line=$(grep -o "Route .* files on the device in [0-9].*" "$out" | head -1 || true)
  echo "${line:-timed out} | link $(curl -s "$proxy/__stats")"
  rm -rf "$cache" "$out"
done
