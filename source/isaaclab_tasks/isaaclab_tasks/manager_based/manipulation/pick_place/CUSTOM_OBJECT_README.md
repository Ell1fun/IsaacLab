# 在 Pick-Place 场景中加载自定义物体

`pickplace_gr1t2_env_cfg.py` 的 `ObjectTableSceneCfg` 里新增了两个可交互刚体
`custom_object_a` 和 `custom_object_b`，方便遥操作时让机器人抓取自己的 USD 资产。
它们和原有的方向盘 `object` 并存，互不影响。

## 怎么用

### 1. 指定 USD 路径

在 `custom_object_a` / `custom_object_b` 的 `spawn=UsdFileCfg(usd_path=...)`
里填你的资产路径，例如：

```python
usd_path="/root/code/force_assests/object_a.usd",
```

### 2. 只想放一个物体

把不需要的那一段整体注释掉即可（从 `custom_object_b =` 到对应的右括号 `)`）。
两个都要就保持原样。

### 3. 调整摆放位置和大小

```python
init_state=RigidObjectCfg.InitialStateCfg(pos=[-0.10, 0.45, 0.9996], rot=[1, 0, 0, 0]),
spawn=UsdFileCfg(usd_path=..., scale=(1.0, 1.0, 1.0), ...),
```

- `pos`: `[x, y, z]`，单位米。方向盘在 `x=-0.45`，自定义物体默认放在其右侧。
  `z` 保持约 `0.9996`（桌面高度），过低会穿模、过高会掉落。
- `rot`: 四元数 `[w, x, y, z]`，控制初始朝向。
- `scale`: 按资产原始尺寸缩放，过大或过小时调整。

## 注意事项

- **prim_path 必须唯一**：`CustomObjectA` / `CustomObjectB` 不能与已有的 `Object` 重名。
- **资产需带碰撞体和物理属性**：要被机器人手抓住，USD 里必须有合理的 collision mesh
  和质量；只有视觉网格会导致手「穿过去」抓不住。
- **掉落终止**：物体低于 `0.5` 米会触发 `object_dropping` 终止条件。
- 本改动**不涉及观测和成功判定**——任务的自动成功判定仍只针对方向盘，
  自定义物体用于遥操作交互/抓取。
