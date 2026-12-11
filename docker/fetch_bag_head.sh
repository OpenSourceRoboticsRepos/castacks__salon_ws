#!/bin/bash
# Download the first N x 100 MB of TartanDrive 2.0 run 2023-11-14-14-26-22_gupta (gupta_0.bag, 31.6 GB
# in total; public S3/Swift bucket, no login) with 16 parallel range requests, then reindex the
# truncated bag with rosbag (inside the image). Default N=160 (16 GB, about the first minute of driving).
# Usage: docker/fetch_bag_head.sh <data_dir> [N]
set -e
OUT=${1:?data dir}; N=${2:-160}; mkdir -p $OUT/parts
E=https://airlab-cloud.andrew.cmu.edu:8080/swift/v1/AUTH_ac8533a83cff4d48bc8c608ad222d330/tartandrive2/bags/2023-11-14-14-26-22_gupta/gupta_0.bag
seq 0 $((N-1)) | xargs -P 16 -I{} bash -c '
 i={}; f='$OUT'/parts/p$(printf %04d $i); a=$((i*100000000)); b=$((a+99999999))
 for t in 1 2 3 4 5; do
  [ -f $f ] && [ $(stat -c%s $f) -eq 100000000 ] && exit 0
  curl --http1.1 -s --max-time 900 -r $a-$b -o $f.tmp '$E' && mv $f.tmp $f
 done'
cat $OUT/parts/p* > $OUT/gupta_0_head_raw.bag && rm -r $OUT/parts
mkdir -p $OUT/reindexed
docker run --rm --entrypoint bash -v $OUT:/data osrr/castacks__salon_ws:demo -c \
  "source /opt/ros/noetic/setup.bash && rosbag reindex --output-dir /data/reindexed /data/gupta_0_head_raw.bag && rosbag info /data/reindexed/gupta_0_head_raw.bag"
mv $OUT/reindexed/gupta_0_head_raw.bag $OUT/gupta_0_head.bag && rm -r $OUT/reindexed $OUT/gupta_0_head_raw.bag
