# CLAUDE.md

## What this is

ROS 1 catkin workspace for **SALON: Self-supervised Adaptive Learning for Off-road Navigation**
(Sivaprakasam et al., ICRA 2025). SALON builds a BEV map of DINOv2 features (VLAD-style residuals
to 8 cluster centres) from camera + lidar, labels the cells under the tyres with a roughness cost
computed from IMU/shock bandpower, and fits a Gaussian process (gpytorch) online on a 400-sample
experience buffer to predict a costmap and a speedmap within seconds of driving.

## Layout

- `src/physics_atv_visual_mapping/` (submodule): `dino_localmapping.py` runs DINOv2 (torch.hub,
  `models/hub`) + VLAD (`data/dino_clusters/*/c_centers.pt`) on `/multisense/left/image_rect_color`,
  projects the features onto `/full_cloud` and publishes the BEV `/dino_gridmap`. Config:
  `config/ros/dino_vlad.yaml` (VLAD cache_dir hard-codes `/home/matthew/salon_ws/...`).
- `src/context_adaptation/` (submodule): `cost_publisher_updated.py` (roughness label
  `/traversability_cost`), `dino_costmap_gp_speed_input_output.py` (online GP, buffer with
  most-common-class/speed eviction, CVaR costmap `/shortrange_costmap` and speedmap). GP
  hyperparameters are loaded from `assets/gp_params/`. Launch: `launch/online_hdif.launch`.
- `src/physics_atv_racepak/`: message definitions (`racepak/rp_shock_sensors`, ...).

Initialise submodules first: `git submodule update --init`.

## Data

TartanDrive 2.0 run `2023-11-14-14-26-22_gupta` (public bucket, no login; gupta_0.bag is 31.6 GB).
`docker/fetch_bag_head.sh <dir> [N]` downloads the first N x 100 MB (default 16 GB = 61 s of
driving) and reindexes the truncated bag.

## Docker (replication)

- `Dockerfile`: CUDA 11.8 devel on Ubuntu 20.04 + ROS Noetic + torch 2.1.2/cu118 + gpytorch 1.11 +
  torch_scatter; DINOv2 hub code pinned to its 2024-06 state (current main needs Python 3.10) and
  ViT-B/14 weights baked in; scipy 1.10 and matplotlib 3.7 from pip (focal's are too old).
- `docker/salon_eval.launch`: the nodes of `online_hdif.launch` (without `cloud_repub.py`, since
  the bag already has `/full_cloud`), with the costmap node wrapped by `docker/salon_eval_node.py`,
  which logs a prequential (test-then-train) roughness prediction for every new buffer sample,
  optionally replaces eviction by FIFO (`fifo:=true`) and overrides `buffer_size`.
- `docker/run_demo.sh <bag> [dur] [rate] [fifo] [buffer_size] [tag]` (entrypoint): roscore with sim
  time, launch, `rosbag play --clock`, then `docker/summarize.py` prints per-window MAE (GP vs
  running mean of past labels), correlation and buffer pairwise distance, and `[demo] RESULT`.

```
docker build --progress=plain -t osrr/castacks__salon_ws:demo .
docker run --rm --gpus all -e ROS_DOMAIN_ID=1 -v <data>:/data -v <out>:/out \
  osrr/castacks__salon_ws:demo /data/gupta_0_head.bag 62
```
GPU required (all nodes call `.cuda()`); about 2 GB VRAM, runs at bag real time on an RTX 3080 Laptop.
