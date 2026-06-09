#!/usr/bin/env bash
set -euo pipefail

# Generate a minimal IsaacLab robot asset config from dump_robot_links output.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
CFG_PATH="${1:-${SCRIPT_DIR}/robot_links.yaml}"

echo "[INFO] generate_robot_asset_cfg.sh"
echo "[INFO] SCRIPT_DIR=${SCRIPT_DIR}"
echo "[INFO] REPO_ROOT=${REPO_ROOT}"
echo "[INFO] CFG_PATH=${CFG_PATH}"

if [[ ! -f "${REPO_ROOT}/isaaclab.sh" ]]; then
  echo "[ERROR] 找不到 ${REPO_ROOT}/isaaclab.sh。请在 IsaacLab 仓库内运行。" >&2
  exit 1
fi

if [[ ! -r "${CFG_PATH}" ]]; then
  echo "[ERROR] 无法读取配置文件: ${CFG_PATH}" >&2
  exit 1
fi

# Read a simple top-level "key: value" field from robot_links.yaml.
yaml_get() {
  local key="$1"
  local default="${2:-}"
  local value
  value="$(
    awk -F: -v k="${key}" '
      $1 ~ "^[[:space:]]*"k"[[:space:]]*$" {
        sub(/^[[:space:]]+/, "", $2);
        sub(/[[:space:]]+$/, "", $2);
        print $2;
        exit
      }
    ' "${CFG_PATH}"
  )"
  if [[ -n "${value}" ]]; then
    printf '%s' "${value}"
  else
    printf '%s' "${default}"
  fi
}

sanitize_name() {
  local s="$1"
  s="$(printf '%s' "${s}" | sed -E 's/[^A-Za-z0-9._-]+/_/g; s/_+/_/g; s/^_+//; s/_+$//')"
  if [[ -z "${s}" ]]; then
    s="robot"
  fi
  printf '%s' "${s}"
}

USD_PATH="$(yaml_get usd_path "")"
OUTPUT_DIR="$(yaml_get output_dir "skills/output")"

if [[ -z "${USD_PATH}" ]]; then
  echo "[ERROR] robot_links.yaml 必须提供 usd_path" >&2
  exit 1
fi

usd_base="$(basename "${USD_PATH}")"
robot_name="$(sanitize_name "${usd_base%.*}")"
analysis_dir="${REPO_ROOT}/${OUTPUT_DIR%/}/${robot_name}/analysis"
robot_info_path="${analysis_dir}/robot_info.json"

robots_dir="${REPO_ROOT}/source/isaaclab_assets/isaaclab_assets/robots"
target_py="${robots_dir}/${robot_name}.py"

step2_dir="${SCRIPT_DIR}/outputs/${robot_name}/step2"
report_path="${step2_dir}/report.txt"
mkdir -p "${step2_dir}"

if [[ ! -r "${robot_info_path}" ]]; then
  {
    echo "generate_robot_asset_cfg 执行失败"
    echo "reason: robot_info.json 不存在或不可读"
    echo "robot_info_path: ${robot_info_path}"
    echo "提示: 请先运行 ./dump_robot_links.sh，确保 analysis/robot_info.json 已生成。"
  } > "${report_path}"
  echo "[ERROR] 找不到 ${robot_info_path}。请先运行 dump_robot_links.sh。" >&2
  exit 1
fi

if command -v python3 >/dev/null 2>&1; then
  PYTHON_BIN="$(command -v python3)"
elif command -v python >/dev/null 2>&1; then
  PYTHON_BIN="$(command -v python)"
elif [[ -x "${REPO_ROOT}/_isaac_sim/python.sh" ]]; then
  PYTHON_BIN="${REPO_ROOT}/_isaac_sim/python.sh"
else
  echo "[ERROR] 找不到可用 Python。需要 python3、python 或 ${REPO_ROOT}/_isaac_sim/python.sh。" >&2
  exit 1
fi

export USD_PATH
export ROBOT_NAME="${robot_name}"
export ROBOT_INFO_PATH="${robot_info_path}"
export TARGET_PY="${target_py}"
export REPORT_PATH="${report_path}"

"${PYTHON_BIN}" - <<'PY'
import json
import os
import re
from pathlib import Path

usd_path = os.environ["USD_PATH"]
robot_name = os.environ["ROBOT_NAME"]
robot_info_path = Path(os.environ["ROBOT_INFO_PATH"])
target_py = Path(os.environ["TARGET_PY"])
report_path = Path(os.environ["REPORT_PATH"])

info = json.loads(robot_info_path.read_text(encoding="utf-8"))
physics = info.get("physics_candidates", {})
usd_stage = info.get("usd_stage", {})

articulation_roots = physics.get("articulation_root_prims", [])
rigid_body_prims = physics.get("rigid_body_prims", [])
joint_prims = physics.get("joint_prims", [])
eef_candidates = physics.get("eef_candidates", [])
base_link_candidates = physics.get("base_link_candidates", [])

default_prim = usd_stage.get("default_prim_path", "")
articulation_root = articulation_roots[0] if articulation_roots else default_prim

def to_module_symbol(name: str) -> str:
    symbol = re.sub(r"[^0-9A-Za-z]+", "_", name).strip("_").upper()
    if not symbol:
        symbol = "ROBOT"
    if symbol[0].isdigit():
        symbol = f"ROBOT_{symbol}"
    return symbol

cfg_symbol = f"{to_module_symbol(robot_name)}_CFG"

content = f'''# Copyright (c) 2022-2026, The Isaac Lab Project Developers.
# All rights reserved.
#
# SPDX-License-Identifier: BSD-3-Clause

"""Generated minimal configuration for the {robot_name} robot.

This file is generated from:
    {robot_info_path}

The configuration intentionally stays minimal. Extend or replace it in downstream
robot/task config files when actuator gains, initial joint positions, or task
specific settings become available.
"""

import isaaclab.sim as sim_utils
from isaaclab.actuators import ImplicitActuatorCfg
from isaaclab.assets.articulation import ArticulationCfg


{cfg_symbol} = ArticulationCfg(
    spawn=sim_utils.UsdFileCfg(
        usd_path={usd_path!r},
        activate_contact_sensors=True,
        rigid_props=sim_utils.RigidBodyPropertiesCfg(
            disable_gravity=False,
            retain_accelerations=False,
            linear_damping=0.0,
            angular_damping=0.0,
            max_linear_velocity=1000.0,
            max_angular_velocity=1000.0,
            max_depenetration_velocity=1.0,
        ),
        articulation_props=sim_utils.ArticulationRootPropertiesCfg(
            enabled_self_collisions=False,
            solver_position_iteration_count=4,
            solver_velocity_iteration_count=0,
        ),
    ),
    init_state=ArticulationCfg.InitialStateCfg(
        pos=(0.0, 0.0, 0.0),
        rot=(1.0, 0.0, 0.0, 0.0),
        joint_pos={{}},
        joint_vel={{".*": 0.0}},
    ),
    soft_joint_pos_limit_factor=0.9,
    actuators={{
        "all_joints": ImplicitActuatorCfg(
            joint_names_expr=[".*"],
            effort_limit_sim=300.0,
            velocity_limit_sim=100.0,
            stiffness=100.0,
            damping=10.0,
        ),
    }},
)
"""Minimal generated ArticulationCfg for {robot_name}.

Detected USD default prim: {default_prim or "N/A"}
Detected articulation root: {articulation_root or "N/A"}
Detected rigid bodies: {len(rigid_body_prims)}
Detected joints: {len(joint_prims)}
"""
'''

target_py.parent.mkdir(parents=True, exist_ok=True)
target_py.write_text(content, encoding="utf-8")

report_lines = [
    "generate_robot_asset_cfg 执行结果",
    f"robot_name: {robot_name}",
    f"usd_path: {usd_path}",
    f"robot_info_path: {robot_info_path}",
    f"target_py: {target_py}",
    f"cfg_symbol: {cfg_symbol}",
    f"default_prim_path: {default_prim}",
    f"articulation_root: {articulation_root}",
    f"rigid_body_count: {len(rigid_body_prims)}",
    f"joint_count: {len(joint_prims)}",
    f"eef_candidate_count: {len(eef_candidates)}",
    f"base_link_candidate_count: {len(base_link_candidates)}",
    "",
    "生成说明:",
    " - 已生成最基础 ArticulationCfg。",
    " - actuator 使用单个 all_joints ImplicitActuatorCfg，占位控制所有关节。",
    " - joint_pos 为空，joint_vel 默认为 {'.*': 0.0}。",
    " - 后续建议基于该 cfg 复制/继承并细化 actuator、初始姿态、关节限位和任务相关 link。",
]
report_path.write_text("\n".join(report_lines) + "\n", encoding="utf-8")

print(f"写出机器人配置: {target_py}")
print(f"写出报告: {report_path}")
PY

echo "[INFO] 完成"
echo "[INFO] robot cfg: ${target_py}"
echo "[INFO] report: ${report_path}"
