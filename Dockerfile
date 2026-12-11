# SALON (ICRA 2025) replication image: ROS 1 Noetic + PyTorch (CUDA 11.8) + gpytorch + DINOv2.
#
# Build (from the workspace root, after `git submodule update --init`):
#   docker build --progress=plain -t osrr/castacks__salon_ws:demo .
# Run the online-learning demo on a TartanDrive 2.0 bag (see docker/fetch_bag_head.sh):
#   docker run --rm --gpus all --name osrr_salon -e ROS_DOMAIN_ID=1 \
#     -v <data>:/data osrr/castacks__salon_ws:demo /data/<bag>.bag [duration_s]
# The demo plays the bag through the paper's launch file (online_hdif.launch: DINOv2+VLAD BEV
# mapping, roughness self-supervision, GP online learning), records the costmap/speedmap/buffer
# topics and prints `[demo] RESULT: PASS|FAIL` with learning statistics.
FROM nvidia/cuda:11.8.0-devel-ubuntu20.04
ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8
RUN apt-get update && apt-get install -y --no-install-recommends curl gnupg2 lsb-release ca-certificates git \
 && curl -sSL https://raw.githubusercontent.com/ros/rosdistro/master/ros.key -o /usr/share/keyrings/ros-archive-keyring.gpg \
 && echo "deb [signed-by=/usr/share/keyrings/ros-archive-keyring.gpg] http://packages.ros.org/ros/ubuntu focal main" > /etc/apt/sources.list.d/ros1.list \
 && apt-get update && apt-get install -y --no-install-recommends \
    ros-noetic-ros-base ros-noetic-rosbag ros-noetic-cv-bridge ros-noetic-tf2-ros ros-noetic-ros-numpy \
    ros-noetic-grid-map-msgs ros-noetic-sensor-msgs ros-noetic-nav-msgs ros-noetic-geometry-msgs \
    python3-pip python3-catkin-tools python3-opencv python3-scipy python3-yaml python3-matplotlib \
 && rm -rf /var/lib/apt/lists/*
RUN pip3 install --no-cache-dir torch==2.1.2 torchvision==0.16.2 --index-url https://download.pytorch.org/whl/cu118 \
 && pip3 install --no-cache-dir torch_scatter -f https://data.pyg.org/whl/torch-2.1.0+cu118.html \
 && pip3 install --no-cache-dir gpytorch==1.11 linear_operator==0.5.2 einops fast-pytorch-kmeans distinctipy \
    segment-anything psutil "numpy<1.25"
WORKDIR /ws
COPY src /ws/src
RUN . /opt/ros/noetic/setup.sh && catkin_make -DPYTHON_EXECUTABLE=/usr/bin/python3 > /tmp/catkin.log 2>&1 || (tail -40 /tmp/catkin.log; false)
# DINOv2 ViT-B/14 code+weights cached where the package looks first (models/hub)
# (current dinov2 main uses Python 3.10 syntax; pin the hub code to its mid-2024 state, py3.8-compatible)
RUN H=/ws/src/physics_atv_visual_mapping/models/hub && mkdir -p $H/checkpoints \
 && git clone -q https://github.com/facebookresearch/dinov2.git $H/facebookresearch_dinov2_main \
 && cd $H/facebookresearch_dinov2_main && git checkout -q $(git rev-list -1 --before=2024-06-01 HEAD) && git log --oneline -1 \
 && curl -sSL -o $H/checkpoints/dinov2_vitb14_pretrain.pth https://dl.fbaipublicfiles.com/dinov2/dinov2_vitb14/dinov2_vitb14_pretrain.pth \
 && python3 -c "import torch; torch.hub.set_dir('$H'); m=torch.hub.load('$H/facebookresearch_dinov2_main','dinov2_vitb14',source='local'); print('dino ok', sum(p.numel() for p in m.parameters()))"
# focal python3-scipy 1.3 lacks Rotation.as_matrix; matplotlib 3.1 lacks rcParam figure.raise_window
RUN pip3 install --no-cache-dir scipy==1.10.1 matplotlib==3.7.5
ENV MPLBACKEND=Agg
# VLAD cluster centres: the config hard-codes the authors' home path
RUN mkdir -p /home/matthew && ln -s /ws /home/matthew/salon_ws
COPY docker /ws/docker
RUN ln -s /ws/docker/salon_eval_node.py /ws/src/context_adaptation/scripts/salon_eval_node.py
ENTRYPOINT ["/ws/docker/run_demo.sh"]
