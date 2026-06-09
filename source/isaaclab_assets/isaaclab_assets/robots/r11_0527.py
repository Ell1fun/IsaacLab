# Copyright (c) 2022-2026, The Isaac Lab Project Developers.
# All rights reserved.
#
# SPDX-License-Identifier: BSD-3-Clause

"""Generated minimal configuration for the r11_0527 robot.

This file is generated from:
    /home/wrx/Desktop/fangweiyi/workspace2/IsaacLab/skills/output/r11_0527/analysis/robot_info.json

The configuration intentionally stays minimal. Extend or replace it in downstream
robot/task config files when actuator gains, initial joint positions, or task
specific settings become available.
"""

import isaaclab.sim as sim_utils
from isaaclab.actuators import ImplicitActuatorCfg
from isaaclab.assets.articulation import ArticulationCfg


R11_0527_CFG = ArticulationCfg(
    spawn=sim_utils.UsdFileCfg(
        usd_path='/workspace/isaaclab/Assets/Robots/salisi/r11_0527.usd',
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
        joint_pos={},
        joint_vel={".*": 0.0},
    ),
    soft_joint_pos_limit_factor=0.9,
    actuators={
        "all_joints": ImplicitActuatorCfg(
            joint_names_expr=[".*"],
            effort_limit_sim=300.0,
            velocity_limit_sim=100.0,
            stiffness=100.0,
            damping=10.0,
        ),
    },
)
"""Minimal generated ArticulationCfg for r11_0527.

Detected USD default prim: /R11_A2_SLDASM
Detected articulation root: /R11_A2_SLDASM/pelvis
Detected rigid bodies: 73
Detected joints: 72
"""
