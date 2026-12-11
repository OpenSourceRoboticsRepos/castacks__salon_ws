---
venue: ICRA
year: 2025
repo: castacks__salon_ws
url: https://github.com/castacks/salon_ws
commit: 5b65c3a
paper: "SALON: Self-supervised Adaptive Learning for Off-road Navigation"
languages: Python (ROS 1 workspace; PyTorch, gpytorch)
ros: ROS 1 Noetic
upstream_docker: none
replication_files: CLAUDE.md, Dockerfile, docker/run_demo.sh, docker/salon_eval.launch, docker/salon_eval_node.py, docker/summarize.py, docker/fetch_bag_head.sh
base_image: nvidia/cuda:11.8.0-devel-ubuntu20.04
gpu_required: "yes"
data: downloaded TartanDrive 2.0 run 2023-11-14-14-26-22_gupta, first 16 GB of gupta_0.bag (61 s of driving), reindexed
demo: plays 61 s of the TartanDrive 2.0 bag through SALON (DINOv2-VLAD BEV mapping, IMU/shock roughness labels, online GP costmap/speedmap) and logs a test-then-train roughness prediction for every buffer sample plus buffer diversity, SALON eviction vs FIFO
run_command: docker build -t osrr/castacks__salon_ws:demo . && docker run --rm --gpus all -e ROS_DOMAIN_ID=1 -v <data>:/data -v <out>:/out osrr/castacks__salon_ws:demo /data/gupta_0_head.bag 62
result: partial
result_detail: "Online learning runs in real time on the paper's ATV data (474 costmaps in 61 s, 58 ms per GP update, first prediction 1 s after driving starts, 238 self-supervised samples); buffer diversity (Table I metric, buffer 100) SALON 1.79 vs FIFO 1.32 (paper 4.3-4.8 vs 3.5-3.6, same direction); GP roughness prediction no better than a running mean (MAE 0.164 vs 0.161, r=0.22); field-trial results (Table IV) not reproducible offline"
fixes: initialised the two submodules; DINOv2 hub code pinned to 2024-06 (current main needs Python 3.10) and weights baked into models/hub; psutil added (fast_pytorch_kmeans); scipy 1.10 (Rotation.as_matrix) and matplotlib 3.7 (figure.raise_window) from pip; symlink /home/matthew/salon_ws for the hard-coded VLAD cluster path; truncated 31.6 GB bag downloaded by HTTP range and reindexed
image_size: 15.4 GB
build_minutes: 25
work_minutes: 95
date: "2026-12-11"
---

## Summary

Partial. The earlier run (2026-12-06) logged this repo as `skipped_nn` because it needs neural-network
inference and online learning. On the training machine, the full SALON pipeline was built in Docker
(ROS Noetic, PyTorch 2.1/CUDA 11.8, gpytorch, DINOv2 ViT-B/14). It was run on the first 61 s of the
TartanDrive 2.0 run the README recommends (`2023-11-14-14-26-22_gupta`). The system produces costmaps
and speedmaps in real time. The GP starts predicting about 1 s after driving begins, and the
experience buffer fills from proprioceptive roughness labels.

The paper's headline numbers come from closed-loop field trials on the ATV (Table IV: interventions,
undesirable behaviours, speed and roughness per lap). These cannot be reproduced from a recording. The
only offline number in the paper is Table I (buffer diversity, SALON eviction vs FIFO), and its trend is
reproduced here: 1.79 vs 1.32 with a 100-sample buffer. Paper: 4.79/4.43/4.33 vs 3.47/3.60/3.59. Absolute
values differ because the feature space and buffer size differ.

A prequential (test-then-train) check of the GP's roughness predictions showed no gain over a running
mean of past labels on this 61 s segment.

## Repository

HEAD 5b65c3a, a ROS 1 workspace with three packages:
- `src/physics_atv_visual_mapping` (submodule, release a2723da): DINOv2 + VLAD BEV feature mapping.
- `src/context_adaptation` (submodule, release f697cd7): roughness cost publisher and the online GP
  costmap/speedmap node. It ships pre-fit GP hyperparameters (`assets/gp_params/`) and several example
  buffers.
- `src/physics_atv_racepak`: message definitions.

Both submodules are public and initialise from GitHub (`.git/modules` about 250 MB). The README points
to the TartanDrive 2.0 GUI for data. The wheelchair data is "available soon". The ANYmal example needs
Wild Visual Navigation.

## Steps

1. Read the paper (arXiv 2412.07826). SALON is not trained offline. The "learning" is a GP refit every
   1 s on a 400-sample buffer of (BEV VLAD feature under the tyres, speed) → roughness label from
   IMU/shock bandpower, with pre-fit kernel hyperparameters loaded from `assets/gp_params`
   (`train_kernel: False` in `GP_base.yaml`). Main claims: field trials (Table IV) and "learns within
   seconds". The only offline table is Table I (avg pairwise distance in the buffer, SALON eviction vs FIFO).
2. Data. The TartanDrive 2.0 GUI script uses an unsigned S3 client on
   `https://airlab-cloud.andrew.cmu.edu:8080/swift/v1/AUTH_.../tartandrive2`, so no login is needed. The
   recommended run has `gupta_0.bag` (31.6 GB) and `gupta_1.bag` (14.3 GB) for 172 s of driving. HTTP/2
   downloads failed (curl exit 92), so HTTP/1.1 was used: about 4 MB/s on one stream and 8.5 MB/s with 16
   parallel range requests. The first 16 GB of `gupta_0.bag` took about 32 min. `rosbag reindex` on the
   truncated file gave a valid 61 s bag with all needed topics (image_rect_color 604, full_cloud 602,
   integrated_to_init 5938, novatel imu 6036, shock_pos 3019, tf).
3. Dockerfile: CUDA 11.8 devel on 20.04, ROS Noetic (ros-base, cv_bridge, tf2, ros_numpy,
   grid_map_msgs), torch 2.1.2+cu118, torch_scatter, gpytorch 1.11, einops, fast-pytorch-kmeans,
   distinctipy, segment-anything (imported unconditionally by `image_pipeline.py`). `catkin_make`
   built all three packages first time.
4. Build errors and fixes:
   - `torch.hub.load('facebookresearch/dinov2')`: `TypeError: unsupported operand type(s) for |: 'type'
     and 'NoneType'`. Current DINOv2 main uses Python 3.10 syntax. Fix: clone dinov2 at its last commit
     before 2024-06-01 into `models/hub/facebookresearch_dinov2_main` (the path the code loads from first)
     and download `dinov2_vitb14_pretrain.pth` into `models/hub/checkpoints`.
   - `ModuleNotFoundError: No module named 'psutil'` (from fast_pytorch_kmeans). Fix: pip install psutil.
   - `'Rotation' object has no attribute 'as_matrix'` (focal scipy 1.3). Fix: pip install scipy 1.10.1.
   - `KeyError: 'figure.raise_window'` (focal matplotlib 3.1). Fix: pip install matplotlib 3.7.5 and set
     `MPLBACKEND=Agg`.
   - The VLAD config hard-codes `cache_dir: /home/matthew/salon_ws/...`. Fix: symlink that path to `/ws`
     in the image, so the shipped `c_centers.pt` is used. No upstream file is edited.
5. Demo harness (`docker/`):
   - `salon_eval.launch` starts the same three nodes as `online_hdif.launch`. It leaves out
     `cloud_repub.py` because the bag already contains the stitched `/full_cloud`.
   - The costmap node is wrapped by `salon_eval_node.py`, which imports the upstream
     `Context_Clusterer` unchanged. It records, for each new buffer sample, the current GP's predicted
     roughness before the sample is added, together with the running mean of the buffer labels as a
     baseline. It can switch eviction to FIFO and override `buffer_size`, and it dumps the final buffer.
   - `run_demo.sh` plays the bag with `--clock` at 1x. `summarize.py` prints the metrics.
6. Runs, each 62 s of bag at real time, about 2.5 min wall time:
   - (a) the paper's config (buffer 400);
   - (b) buffer 100 with SALON eviction;
   - (c) buffer 100 with FIFO.
   61 s at the paper's update rate (5 samples/s) does not fill the 400-sample buffer, so the eviction
   comparison needs a smaller buffer for the eviction policy to act. The buffer size is the stated
   reduction. GPU memory about 2 GB, 16 GB card.

## Result

Run (a), paper config:
```
[demo] playing /data/gupta_0_head.bag for 62s at rate 1.0 (fifo=false buffer_size=0)
[summary] /out/salon.json fifo=False samples=238 maps=474
[summary]   0-10 s    n= 42  MAE GP=0.0928  MAE running-mean=0.1117  corr GP=0.377
[summary]   10-20 s   n= 47  MAE GP=0.1670  MAE running-mean=0.1797  corr GP=-0.228
[summary]   20-30 s   n= 44  MAE GP=0.0994  MAE running-mean=0.0804  corr GP=0.317
[summary]   30-45 s   n= 48  MAE GP=0.2409  MAE running-mean=0.2678  corr GP=-0.081
[summary]   45-60 s   n= 52  MAE GP=0.2006  MAE running-mean=0.1530  corr GP=-0.042
[summary]   label_mean = 0.375  label_std = 0.219
[summary]   mae_gp_all = 0.1636  mae_mean_all = 0.1609  corr_gp_all = 0.217
[summary]   first_prediction_s = 0.969
[summary]   buffer_n = 238  buffer_pairwise_dist = 1.642
[demo] RESULT: PASS
```
Costmap node: 474 maps, mean 58 ms per update (`0.0193 total time 10 buffer_idx`). Speedmap range
4.5–7.7 m/s while the ATV drove at up to 9 m/s.

Buffer diversity, Table I analogue (buffer 100; distance over the 8 VLAD dims/residual_max plus speed):

| buffer policy | avg pairwise distance (this run) | paper Table I (3 trajectories) |
|---|---|---|
| SALON (evict most common class + speed bin) | 1.79 | 4.79 / 4.43 / 4.33 |
| FIFO | 1.32 | 3.47 / 3.60 / 3.59 |
| ratio | 1.36 | 1.38 / 1.23 / 1.21 |

Prequential MAE with buffer 100: SALON 0.170 (running mean 0.165, r=0.22); FIFO 0.171 (0.171, r=0.29).

Paper's main result (Table IV, field trials; totals over 5 laps): SALON 3–4 interventions vs 19–23 for
the Geometry/GANav/HDIF baselines and 4 for Velociraptor. Not reproducible: it needs the robot driving
closed-loop with MPPI on the costmaps.

## How to reproduce

```
git clone -b osrr-replication https://github.com/OpenSourceRoboticsRepos/castacks__salon_ws.git
cd castacks__salon_ws
git submodule update --init
docker build --progress=plain -t osrr/castacks__salon_ws:demo .
docker/fetch_bag_head.sh <data> 160     # first 16 GB of gupta_0.bag (~30 min at 8 MB/s) + rosbag reindex
docker run --rm --gpus all -e ROS_DOMAIN_ID=1 -v <data>:/data -v <out>:/out \
  osrr/castacks__salon_ws:demo /data/gupta_0_head.bag 62                    # paper config
# Table I analogue: args are <bag> <dur> <rate> <fifo> <buffer_size> <tag>
docker run ... osrr/castacks__salon_ws:demo /data/gupta_0_head.bag 62 1.0 false 100 salon_b100
docker run ... osrr/castacks__salon_ws:demo /data/gupta_0_head.bag 62 1.0 true  100 fifo_b100
```

## Limitations / notes

- The earlier run (2026-12-06) skipped this repo for NN inference/online learning (`skipped_nn`). This
  run on the training machine replaces that result.
- The main quantitative claims (Table IV) are closed-loop field trials and were not attempted. Only the
  online-learning pipeline and the Table I buffer-diversity trend were checked offline.
- Only 61 s of one run was used (download-limited; the full run is 46 GB). One run per setting, with no
  seeds. The SALON eviction samples randomly, so the numbers vary between runs.
- The prequential roughness error is a metric added for this replication; the paper does not report
  it. On this segment the GP's predictions are no better than a running mean of past labels.
  Possible causes, none verified: the roughness labels are noisy at 5 Hz, the features under the
  tyres change little within 61 s, and the hyperparameters are pre-fit on the authors' data.
- The labels averaged 0.38, above `max_cost` 0.25 in `GP_base.yaml`. The roughness normalisation
  statistics are hard-coded in `cost_publisher_updated.py` and were left unchanged.
- The Table I distance space in the paper is unspecified, so only the ratio is comparable.
- xFormers is not installed (DINOv2 warns and falls back to standard attention). Real time was still met
  on the RTX 3080 Laptop.
- The image is 15.4 GB (CUDA devel base, torch, ROS). There is no CPU-only path: the nodes hard-code
  `.cuda()`.
