#!/usr/bin/env bash
set -euo pipefail

# Resolve the script directory, repository root, and optional config path.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

CFG_PATH="${1:-${SCRIPT_DIR}/robot_links.yaml}"

# Print basic runtime context so failures are easier to debug.
echo "[INFO] dump_robot_links.sh"
echo "[INFO] SCRIPT_DIR=${SCRIPT_DIR}"
echo "[INFO] REPO_ROOT=${REPO_ROOT}"
echo "[INFO] CFG_PATH=${CFG_PATH}"

# Ensure the script is executed from a valid IsaacLab checkout.
if [[ ! -f "${REPO_ROOT}/isaaclab.sh" ]]; then
  echo "[ERROR] 找不到 ${REPO_ROOT}/isaaclab.sh。请在 IsaacLab 仓库内运行。" >&2
  exit 1
fi

# Show current file permissions before doing anything else.
echo "[INFO] 预检查: 文件权限"
ls -l "${SCRIPT_DIR}/dump_robot_links.sh" "${CFG_PATH}" || true

# Try to make the YAML readable if it was created with restrictive permissions.
if [[ ! -r "${CFG_PATH}" ]]; then
  echo "[WARN] ${CFG_PATH} 不可读，尝试 chmod a+r ..."
  chmod a+r "${CFG_PATH}" || true
fi

# Stop early if the configuration file still cannot be read.
if [[ ! -r "${CFG_PATH}" ]]; then
  echo "[ERROR] 仍然无法读取 ${CFG_PATH}（Permission denied）。请在容器内执行: chmod a+r ${CFG_PATH}" >&2
  exit 1
fi

# Print a stable code slice so the user can verify which script version is running.
echo "[INFO] 预检查: 脚本关键片段(65-90行)"
sed -n '65,90p' "${SCRIPT_DIR}/dump_robot_links.sh" || true

# Read a single top-level "key: value" field from the lightweight YAML config.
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

# Load required and optional parameters from robot_links.yaml.
USD_PATH="$(yaml_get usd_path "")"
if [[ -z "${USD_PATH}" ]]; then
  echo "robot_links.yaml 必须提供 usd_path" >&2
  exit 1
fi

PRIM_PATH="$(yaml_get prim_path "/World/RobotInspect/Robot")"
OUTPUT_DIR="$(yaml_get output_dir "skills/output")"
DEVICE="$(yaml_get device "cpu")"
TASK="$(yaml_get task "")"
TASK_DESCRIPTION="$(yaml_get task_description "")"

export USD_PATH
export PRIM_PATH
export OUTPUT_DIR
export DEVICE
export TASK
export TASK_DESCRIPTION

# Always run relative to the IsaacLab repo root.
cd "${REPO_ROOT}"

# Ensure the base output directory exists before generating per-USD output.
mkdir -p "${OUTPUT_DIR}" 2>/dev/null || true

# Fail fast if the requested output root cannot be created at all.
if [[ ! -d "${OUTPUT_DIR}" ]]; then
  echo "[ERROR] 无法创建输出目录: ${OUTPUT_DIR}" >&2
  echo "[ERROR] 请检查父目录权限，或手动创建后重试。" >&2
  exit 1
fi

# If the default output root is not writable, fall back to a user-owned directory.
if [[ ! -w "${OUTPUT_DIR}" ]]; then
  echo "[WARN] 输出目录不可写: ${OUTPUT_DIR}" >&2
  ls -ld "${OUTPUT_DIR}" || true
  echo "[WARN] 尝试切换到当前用户可写的备用目录..." >&2
  fallback_output_dir="${SCRIPT_DIR}/output_$(id -un)"
  mkdir -p "${fallback_output_dir}" 2>/dev/null || true
  if [[ ! -d "${fallback_output_dir}" || ! -w "${fallback_output_dir}" ]]; then
    echo "[ERROR] 备用输出目录也不可写: ${fallback_output_dir}" >&2
    echo "[ERROR] 典型修复方式:" >&2
    echo "  sudo chown -R $(id -un):$(id -gn) \"${OUTPUT_DIR}\"" >&2
    echo "  或 sudo chmod -R u+rwX \"${OUTPUT_DIR}\"" >&2
    exit 1
  fi
  OUTPUT_DIR="${fallback_output_dir}"
  export OUTPUT_DIR
  echo "[INFO] 已切换输出目录到: ${OUTPUT_DIR}"
fi

# Convert arbitrary file names into stable directory-safe names.
sanitize_name() {
  local s="$1"
  s="$(printf '%s' "${s}" | sed -E 's/[^A-Za-z0-9._-]+/_/g; s/_+/_/g; s/^_+//; s/_+$//')"
  if [[ -z "${s}" ]]; then
    s="robot"
  fi
  printf '%s' "${s}"
}

# Build a stable output layout: output/<usd_stem>/analysis/
usd_base="$(basename "${USD_PATH}")"
usd_stem="${usd_base%.*}"
usd_stem="$(sanitize_name "${usd_stem}")"
ROBOT_OUTPUT_DIR="${OUTPUT_DIR%/}/${usd_stem}"
OUT_DIR="${ROBOT_OUTPUT_DIR}/analysis"
mkdir -p "${ROBOT_OUTPUT_DIR}" 2>/dev/null || true
mkdir -p "${OUT_DIR}" 2>/dev/null || true

# Fail early if the per-robot output directory still cannot be created.
if [[ ! -d "${OUT_DIR}" ]]; then
  echo "[ERROR] 无法创建机器人输出目录: ${OUT_DIR}" >&2
  exit 1
fi

# Keep only the final files needed for robot cfg generation and downstream task cfg work.
rm -f \
  "${OUT_DIR}/robot_info.yaml" \
  "${OUT_DIR}/all_prims.txt" \
  "${OUT_DIR}/rigid_body_prims.txt" \
  "${OUT_DIR}/articulation_root_prims.txt" \
  "${OUT_DIR}/joint_prims.txt" \
  "${OUT_DIR}/suspicious_robot_prims.txt" \
  "${OUT_DIR}/asset_references.json" \
  "${OUT_DIR}/generated_robot_cfg.py" \
  "${OUT_DIR}/body_names.txt" \
  "${OUT_DIR}/joint_names.txt" 2>/dev/null || true

# Write an early report before IsaacLab starts so path/debug info is preserved on crash.
{
  echo "dump_robot_links 执行结果(预检查)"
  echo "usd_path: ${USD_PATH}"
  echo "prim_path: ${PRIM_PATH}"
  echo "device: ${DEVICE}"
  echo "task: ${TASK}"
  echo "task_description: ${TASK_DESCRIPTION}"
  echo "out_dir: ${OUT_DIR}"
  echo "os_path_exists: $(test -e "${USD_PATH}" && echo true || echo false)"
} > "${OUT_DIR}/report.txt" 2>/dev/null || true

export OUT_DIR

# Generate the Python runtime script on the fly, then delete it on exit.
TMP_PY="${SCRIPT_DIR}/.dump_robot_links_runtime.py"
cleanup() {
  rm -f "${TMP_PY}"
}
trap cleanup EXIT

cat > "${TMP_PY}" <<'PY'
import hashlib
import json
import os
import re
from pathlib import Path
from typing import Any

# Read normalized inputs from the shell environment.
usd_path = os.environ['USD_PATH']
prim_path = os.environ.get('PRIM_PATH', '/World/RobotInspect/Robot')
device = os.environ.get('DEVICE', 'cpu')
out_dir_env = os.environ.get('OUT_DIR', '')
output_root = Path(os.environ.get('OUTPUT_DIR', 'skills/output')).expanduser().resolve()
task = os.environ.get('TASK', '')
task_description = os.environ.get('TASK_DESCRIPTION', '')

# Keep generated directory and file names shell-safe and readable.
def sanitize_name(name: str) -> str:
    name = name.strip()
    name = re.sub(r'[^A-Za-z0-9._-]+', '_', name)
    name = re.sub(r'_+', '_', name)
    return name.strip('_') or 'robot'

stem = Path(usd_path).name
stem = stem.rsplit('.', 1)[0]
stem = sanitize_name(stem)

# Reuse the shell-computed output directory when provided.
out_dir = Path(out_dir_env).expanduser().resolve() if out_dir_env else (output_root / stem / 'analysis')
out_dir.mkdir(parents=True, exist_ok=True)

# Small helper for consistently writing UTF-8 text files.
def safe_write(path: Path, text: str) -> None:
    path.write_text(text, encoding='utf-8')

# Serialize nested Python objects into a simple YAML-like text format.
def dump_yaml_like(obj: Any, indent: int = 0) -> str:
    sp = '  ' * indent
    if obj is None:
        return 'null'
    if isinstance(obj, bool):
        return 'true' if obj else 'false'
    if isinstance(obj, (int, float)):
        return str(obj)
    if isinstance(obj, str):
        if obj == '' or any(c in obj for c in [':', '#', '{', '}', '[', ']', '\n', '\r', '\t']):
            return json.dumps(obj, ensure_ascii=False)
        return obj
    if isinstance(obj, list):
        if not obj:
            return '[]'
        lines = []
        for item in obj:
            if isinstance(item, (dict, list)):
                lines.append(f"{sp}- {dump_yaml_like(item, indent + 1)}")
            else:
                lines.append(f"{sp}- {dump_yaml_like(item, 0)}")
        return '\n'.join(lines)
    if isinstance(obj, dict):
        if not obj:
            return '{}'
        lines = []
        for k, v in obj.items():
            key = str(k)
            if isinstance(v, (dict, list)):
                lines.append(f"{sp}{key}:")
                lines.append(dump_yaml_like(v, indent + 1))
            else:
                lines.append(f"{sp}{key}: {dump_yaml_like(v, 0)}")
        return '\n'.join(lines)
    return json.dumps(str(obj), ensure_ascii=False)

# Start building a structured summary that will later be written to json/yaml.
info: dict[str, Any] = {
    'input': {
        'usd_path': usd_path,
        'prim_path': prim_path,
        'device': device,
        'task': task,
        'task_description': task_description,
    },
    'usd_check': {
        'os_path_exists': os.path.exists(usd_path),
    },
    'outputs': {
        'out_dir': str(out_dir),
    },
}
simulation_app = None

# Check whether the USD path is accessible as a local file or an Omniverse/Nucleus asset.
try:
    from isaaclab.utils.assets import check_file_path
    info['usd_check']['check_file_path'] = check_file_path(usd_path)
except Exception as e:
    info['usd_check']['check_file_path_error'] = repr(e)

usd_accessible = info['usd_check']['os_path_exists'] or info['usd_check'].get('check_file_path') in (1, 2)

# If the USD exists, boot IsaacLab and inspect the USD stage directly.
if usd_accessible:
    from isaaclab.app import AppLauncher
    app_launcher = AppLauncher(headless=True, device=device)
    simulation_app = app_launcher.app

    from pxr import Sdf, Usd, UsdPhysics

    # Open the stage and collect a few top-level stage facts first.
    stage = Usd.Stage.Open(usd_path)
    if not stage:
        raise RuntimeError(f'Unable to open USD stage: {usd_path}')

    default_prim = stage.GetDefaultPrim()
    default_prim_path = default_prim.GetPath().pathString if default_prim and default_prim.IsValid() else ''
    root_children = [child.GetPath().pathString for child in stage.GetPseudoRoot().GetChildren()]

    all_prim_paths = []
    prim_type_counts: dict[str, int] = {}
    rigid_body_prims = []
    articulation_root_prims = []
    joint_prims = []
    xform_prims = []
    suspicious_robot_prims = []
    references = []
    payloads = []

    usd_dir = Path(usd_path).resolve().parent

    # Resolve relative asset references against the current USD directory.
    def resolve_asset_path(asset_path: str) -> str:
        if not asset_path:
            return ''
        if asset_path.startswith(('omniverse://', 'http://', 'https://')):
            return asset_path
        if os.path.isabs(asset_path):
            return asset_path
        return str((usd_dir / asset_path).resolve())

    # Collect reference/payload entries for each prim so missing dependencies are visible.
    def collect_asset_items(prim, item_list_name: str, target: list[dict[str, Any]]) -> None:
        for prim_spec in prim.GetPrimStack():
            item_list = getattr(prim_spec, item_list_name, None)
            if item_list is None:
                continue
            for item in item_list.prependedItems:
                asset_path = str(item.assetPath)
                resolved = resolve_asset_path(asset_path)
                exists = False
                if resolved and not resolved.startswith(('omniverse://', 'http://', 'https://')):
                    exists = os.path.exists(resolved)
                target.append(
                    {
                        'prim_path': prim.GetPath().pathString,
                        'asset_path': asset_path,
                        'resolved_asset_path': resolved,
                        'exists': exists,
                    }
                )

    # Traverse the full USD tree and classify prims by type and physics-related traits.
    for prim in stage.Traverse():
        prim_path = prim.GetPath().pathString
        prim_type = prim.GetTypeName() or '<unknown>'
        applied = list(prim.GetAppliedSchemas())
        name_lower = prim.GetName().lower()

        all_prim_paths.append(prim_path)
        prim_type_counts[prim_type] = prim_type_counts.get(prim_type, 0) + 1

        if prim_type == 'Xform':
            xform_prims.append(prim_path)
        if any('PhysicsRigidBodyAPI' in s for s in applied):
            rigid_body_prims.append(prim_path)
        if any('PhysicsArticulationRootAPI' in s for s in applied):
            articulation_root_prims.append(prim_path)
        if prim_type.endswith('Joint') or prim_type in {
            'PhysicsRevoluteJoint',
            'PhysicsPrismaticJoint',
            'PhysicsFixedJoint',
            'PhysicsSphericalJoint',
            'PhysicsDistanceJoint',
            'PhysicsD6Joint',
        }:
            joint_prims.append(prim_path)
        if any(k in name_lower for k in ('robot', 'arm', 'gripper', 'hand', 'wrist', 'joint', 'base', 'link')):
            suspicious_robot_prims.append(prim_path)

        collect_asset_items(prim, 'referenceList', references)
        collect_asset_items(prim, 'payloadList', payloads)

    reference_items = references + payloads
    missing_asset_items = [item for item in reference_items if item['resolved_asset_path'] and not item['exists']]

    # Heuristically suggest likely end-effector and base candidates from prim names.
    keywords = ('hand', 'wrist', 'gripper', 'tool', 'ee')
    eef_candidates = [p for p in rigid_body_prims + suspicious_robot_prims if any(k in p.lower() for k in keywords)]
    eef_candidates = list(dict.fromkeys(eef_candidates))
    safe_write(out_dir / 'eef_candidates.txt', ('\n'.join(eef_candidates) + '\n') if eef_candidates else '')

    base_link_candidates = [p for p in rigid_body_prims + suspicious_robot_prims if any(k in p.lower() for k in ('base', 'pelvis', 'torso', 'trunk', 'root'))]
    base_link_candidates = list(dict.fromkeys(base_link_candidates))
    safe_write(out_dir / 'base_link_candidates.txt', ('\n'.join(base_link_candidates) + '\n') if base_link_candidates else '')

    generated_cfg_kind = 'generic_usd'
    if articulation_root_prims or joint_prims or rigid_body_prims:
        generated_cfg_kind = 'possible_robot_or_physics_asset'

    # Store the derived stage summary and candidate lists in machine-readable form.
    info['usd_stage'] = {
        'default_prim_path': default_prim_path,
        'root_children': root_children,
        'prim_count': len(all_prim_paths),
        'prim_type_counts': prim_type_counts,
        'rigid_body_count': len(rigid_body_prims),
        'articulation_root_count': len(articulation_root_prims),
        'joint_count': len(joint_prims),
        'missing_asset_reference_count': len(missing_asset_items),
        'generated_cfg_kind': generated_cfg_kind,
    }
    info['physics_candidates'] = {
        'rigid_body_prims': rigid_body_prims,
        'articulation_root_prims': articulation_root_prims,
        'joint_prims': joint_prims,
        'eef_candidates': eef_candidates,
        'base_link_candidates': base_link_candidates,
        'suspicious_robot_prims': suspicious_robot_prims,
    }
    info['asset_references'] = {
        'references': references,
        'payloads': payloads,
        'missing_items': missing_asset_items,
    }
else:
    # If the USD cannot be opened, still create the minimal expected outputs.
    safe_write(out_dir / 'eef_candidates.txt', '')
    safe_write(out_dir / 'base_link_candidates.txt', '')

# Always write the structured summary files and a human-readable report.
safe_write(out_dir / 'robot_info.json', json.dumps(info, ensure_ascii=False, indent=2) + '\n')

report_lines = []
report_lines.append('dump_robot_links 执行结果')
report_lines.append(f"cfg: {Path(__file__).name if '__file__' in globals() else 'inline'}")
report_lines.append(f'usd_path: {usd_path}')
report_lines.append(f'prim_path: {prim_path}')
report_lines.append(f'device: {device}')
report_lines.append(f'task: {task}')
report_lines.append(f'task_description: {task_description}')
report_lines.append(f'out_dir: {out_dir}')
report_lines.append(f'usd_accessible: {usd_accessible}')
if 'usd_stage' in info:
    report_lines.append(f"default_prim_path: {info['usd_stage'].get('default_prim_path', '')}")
    report_lines.append(f"prim_count: {info['usd_stage'].get('prim_count', 0)}")
    report_lines.append(f"rigid_body_count: {info['usd_stage'].get('rigid_body_count', 0)}")
    report_lines.append(f"articulation_root_count: {info['usd_stage'].get('articulation_root_count', 0)}")
    report_lines.append(f"joint_count: {info['usd_stage'].get('joint_count', 0)}")
    report_lines.append(f"missing_asset_reference_count: {info['usd_stage'].get('missing_asset_reference_count', 0)}")
    report_lines.append(f"generated_cfg_kind: {info['usd_stage'].get('generated_cfg_kind', '')}")
report_lines.append('')
report_lines.append('输出文件:')
report_lines.append(' - robot_info.json')
report_lines.append(' - eef_candidates.txt / base_link_candidates.txt')
report_lines.append(' - README.md')
safe_write(out_dir / 'report.txt', '\n'.join(report_lines) + '\n')

# Generate a markdown guide so users can understand every output file at a glance.
readme_lines = []
readme_lines.append(f'# dump_robot_links 输出说明')
readme_lines.append('')
readme_lines.append(f'- `usd_path`: `{usd_path}`')
readme_lines.append(f'- `prim_path`: `{prim_path}`')
readme_lines.append(f'- `device`: `{device}`')
readme_lines.append(f'- `task`: `{task}`')
readme_lines.append(f'- `task_description`: `{task_description}`')
readme_lines.append(f'- `out_dir`: `{out_dir}`')
readme_lines.append('')
readme_lines.append('## 目录命名规则')
readme_lines.append('')
readme_lines.append(f'- 当前输出采用固定结构：`output/{stem}/analysis/`。')
readme_lines.append('- `output/<usd_stem>/` 用来按机器人名称归档。')
readme_lines.append('- `analysis/` 是当前脚本的分析结果子目录，后续如果需要也可以在同级增加别的子目录。')
readme_lines.append('')
readme_lines.append('## 文件说明')
readme_lines.append('')
readme_lines.append('- `report.txt`: 人类快速阅读的执行摘要，记录输入参数、输出目录、是否成功访问 USD，以及关键统计。')
readme_lines.append('- `robot_info.json`: 结构化完整结果，适合后续脚本或程序读取。')
readme_lines.append('- `eef_candidates.txt`: 基于名称关键词推断出的末端执行器候选，写 pick_place 任务时优先看这个。')
readme_lines.append('- `base_link_candidates.txt`: 基于名称关键词推断出的 base/pelvis/torso/root 候选，常用于 base link 选择。')
readme_lines.append('- 其它详细原始信息没有再单独拆分成多个 txt，而是统一保存在 `robot_info.json` 里。')
readme_lines.append('')
readme_lines.append('## 当前这次输出里你最该先看什么')
readme_lines.append('')
readme_lines.append('- 如果你要判断这个 USD 能不能当机器人用：先看 `robot_info.json` 里的 `usd_stage` 和 `physics_candidates`。')
readme_lines.append('- 如果你要给 pick_place 写末端观测/成功条件：先看 `eef_candidates.txt` 和 `base_link_candidates.txt`。')
readme_lines.append('- 如果你想让后续脚本直接消费：优先读取 `robot_info.json`。')
readme_lines.append('')
readme_lines.append('## 注意')
readme_lines.append('')
readme_lines.append('- `eef_candidates.txt` 或 `base_link_candidates.txt` 为空时，通常表示脚本没有通过名称规则找到明显候选，此时请回到 `robot_info.json` 手动查 prim。')
readme_lines.append('- `robot_info.json` 仍然会保留完整扫描信息，所以删掉拆分 txt 不会影响后续生成机器人 cfg。')
safe_write(out_dir / 'README.md', '\n'.join(readme_lines) + '\n')

print(f'写出目录: {out_dir}')
print('report.txt / README.md / robot_info.json / eef_candidates.txt / base_link_candidates.txt')
if simulation_app is not None:
    simulation_app.close()
PY

# Run the generated Python inspector through IsaacLab and preserve the exit code.
set +e
./isaaclab.sh -p "${TMP_PY}"
exit_code=$?
set -e

# Append failure diagnostics into report.txt so crashes can be debugged later.
if [[ ${exit_code} -ne 0 ]]; then
  {
    echo ""
    echo "----"
    echo "[ERROR] isaaclab.sh 执行失败"
    echo "exit_code: ${exit_code}"
    echo "提示: 如果出现 Segmentation fault，优先尝试在 robot_links.yaml 里设置 device: cpu，并确认容器有正确的 GPU/驱动或改用 CPU 模式。"
  } >> "${OUT_DIR}/report.txt" 2>/dev/null || true
  exit "${exit_code}"
fi
