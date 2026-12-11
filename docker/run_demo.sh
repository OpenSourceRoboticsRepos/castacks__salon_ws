#!/bin/bash
# Usage: run_demo.sh <bag> [duration_s=60] [rate=1.0] [fifo=false] [buffer_size=0(config:400)] [tag=salon]
# Plays a TartanDrive 2.0 bag through SALON (DINOv2-VLAD BEV mapping + roughness self-supervision +
# online GP) and writes /out/<tag>.json, then prints the summary and [demo] RESULT.
set -e
BAG=${1:?bag path}; DUR=${2:-60}; RATE=${3:-1.0}; FIFO=${4:-false}; BS=${5:-0}; TAG=${6:-salon}
mkdir -p /out
source /ws/devel/setup.bash
export ROS_HOME=/tmp/ros
roscore > /tmp/roscore.log 2>&1 &
until rostopic list > /dev/null 2>&1; do sleep 0.5; done
rosparam set use_sim_time true
roslaunch /ws/docker/salon_eval.launch fifo:=$FIFO buffer_size:=$BS out:=/out/$TAG.json > /out/$TAG.launch.log 2>&1 &
LPID=$!
# wait for DINOv2 to be on the GPU and the costmap node to be ready
for i in $(seq 1 180); do kill -0 $LPID 2>/dev/null || { cat /out/$TAG.launch.log; echo "[demo] RESULT: FAIL (launch died)"; exit 1; }; grep -q "DONE WITH INIT" /out/$TAG.launch.log && rosnode list 2>/dev/null | grep -q visual_localmapping && break; sleep 1; done
sleep 10
echo "[demo] playing $BAG for ${DUR}s at rate $RATE (fifo=$FIFO buffer_size=$BS)"
rosbag play --clock -q -r $RATE -u $DUR "$BAG" --topics /multisense/left/image_rect_color /multisense/left/camera_info \
  /full_cloud /integrated_to_init /novatel/imu/data /shock_pos /mux/joy /tf /tf_static
sleep 3
kill -INT $LPID; wait $LPID || true
grep -E "total time|WARN|Error|error" /out/$TAG.launch.log | tail -5 || true
python3 /ws/docker/summarize.py /out/$TAG.json
