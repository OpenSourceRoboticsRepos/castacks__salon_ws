#!/usr/bin/env python3
"""OSRR evaluation wrapper around SALON's online costmap node (unchanged upstream code).

Runs context_adaptation/scripts/dino_costmap_gp_speed_input_output.py's Context_Clusterer and adds
a prequential (test-then-train) log: every time the node adds a self-supervised sample
(BEV DINOv2-VLAD feature under the tires + speed -> measured roughness) to its buffer, the
current GP first predicts that sample's roughness. With ~fifo:=true the buffer eviction is
replaced by FIFO (the paper's Table I baseline). At shutdown it writes a JSON with all
predictions and the final buffer (for the pairwise-distance diversity metric).
"""
import importlib.util, json, os, sys, time
import numpy as np, rospy, rospkg, torch, yaml, gpytorch

rp = rospkg.RosPack()
path = os.path.join(rp.get_path("context_adaptation"), "scripts", "dino_costmap_gp_speed_input_output.py")
spec = importlib.util.spec_from_file_location("salon_node", path)
salon = importlib.util.module_from_spec(spec); spec.loader.exec_module(salon)


class EvalClusterer(salon.Context_Clusterer):
    def __init__(self, *a, fifo=False, out="/tmp/salon_eval.json", **k):
        self.fifo = fifo
        self.out = out
        self.records = []
        self.t0 = None
        self.n_maps = 0
        super().__init__(*a, **k)

    def _predict(self, sample):
        if self.gp is None or self.buffer_idx < 5 + self.num_insert:
            return None
        with torch.no_grad():
            x = ((sample - self.in_mean) / self.in_std)[None, :-1]
            self.gp.eval(); self.likelihood.eval()
            m = self.likelihood(self.gp(x)).mean
            return float(m[0] * self.in_std[-1] + self.in_mean[-1])

    def _log(self, sample, label):
        now = rospy.get_time()
        if self.t0 is None:
            self.t0 = now
        past = self.train_in_buffer[self.num_insert:self.buffer_idx, -1]
        self.records.append(dict(t=now - self.t0, label=float(label), gp=self._predict(sample),
                                 mean_past=float(past.mean()) if past.numel() else None,
                                 n=int(self.buffer_idx), vel=float(sample[-2])))

    def update_train_buffer(self, input, label, class_id):
        self._log(input, label)
        super().update_train_buffer(input, label, class_id)

    def insert_train_buffer(self, input, label, class_id, idx):
        self._log(input, label)
        if self.fifo:
            # FIFO over the self-supervised part of the buffer (keeps the 8 human labels)
            idx = self.num_insert + int(np.argmin(self.toi[self.num_insert:]))
            self.toi[idx] = self.hz_counter + 1e9  # most recent
        super().insert_train_buffer(input, label, class_id, idx)

    def run_map(self, event):
        if self.new_msg:
            self.n_maps += 1
        super().run_map(event)

    def dump(self):
        buf = self.train_in_buffer[self.num_insert:self.buffer_idx].cpu().numpy()
        json.dump(dict(fifo=self.fifo, records=self.records, n_maps=self.n_maps,
                       buffer=buf.tolist()), open(self.out, "w"))
        print("[eval] wrote %s (%d samples, %d maps)" % (self.out, len(self.records), self.n_maps), flush=True)


def main():
    rospy.init_node("context_publisher", log_level=rospy.INFO)
    g = lambda n: rospy.get_param("~" + n)
    cfg = yaml.safe_load(open(g("config_file")))
    bs = rospy.get_param("~buffer_size", 0)
    if bs:
        cfg["BEHAVIOR"]["buffer_size"] = int(bs)
    node = EvalClusterer(g("cost_topic"), g("odom_topic"), g("gridmap_topic"), g("costmap_topic"),
                         g("vel_pub_topic"), cfg, fifo=rospy.get_param("~fifo", False),
                         out=rospy.get_param("~out", "/tmp/salon_eval.json"))
    rospy.on_shutdown(node.dump)
    rospy.spin()


if __name__ == "__main__":
    main()
