"""
SLiMECORE Offline & LAN Control and Settings Manager
Provides full reading, writing, and factory resetting of:
- Mouse Sensitivity
- Mouse Left/Right (Normal Yaw: Right is Right, Left is Left)
- Mouse Up/Down (Inverted Pitch: Game's Natural Default)
- Gamepad Sensitivity, Deadzones, and Invert Axes
- Gameplay toggles (Slime Form, Slime Charge)
- Action and Axis Keybindings (WASD, Abilities, Fire, Jump, Slide, etc.)
- Debug Exec Keybindings (F1 - F9)
Updates both:
  GASShooter/Config/DefaultInput.ini
  Saved/Config/WindowsClient/GameUserSettings.ini
  Saved/Config/WindowsClient/Input.ini
"""

import os
import sys
import re
import struct
import shutil

_SCRIPT_DIR = os.path.dirname(os.path.abspath(__file__))
if os.path.isdir(os.path.join(_SCRIPT_DIR, "GASShooter")):
    GAME_ROOT = _SCRIPT_DIR
elif os.path.isdir(os.path.join(_SCRIPT_DIR, "SLIMECORE Playtest", "GASShooter")):
    GAME_ROOT = os.path.join(_SCRIPT_DIR, "SLIMECORE Playtest")
else:
    GAME_ROOT = _SCRIPT_DIR

SAVED_CONFIG_DIR = os.path.join(GAME_ROOT, "GASShooter", "Saved", "Config", "WindowsClient")
INPUT_INI = os.path.join(SAVED_CONFIG_DIR, "Input.ini")
GAME_USER_SETTINGS_INI = os.path.join(SAVED_CONFIG_DIR, "GameUserSettings.ini")

DEFAULT_SETTINGS = {
    # Mouse & Aim
    "MouseSensitivity": 0.50,
    "bInvertMouseY": True,   # Inverted (Game's Natural Default)
    "bInvertMouseX": False,  # Normal (Right is Right, Left is Left)
    # Gamepad
    "ControllerSensitivity": 0.50,
    "bInvertControllerY": False,
    "bInvertControllerX": False,
    "GamepadMoveStickDeadZone": 0.15,
    "GamepadLookStickDeadZone": 0.25,
    # Gameplay Toggles
    "bToggleSlimeForm": True,
    "bToggleSlimeCharge": False,
    # Keybinds
    "MoveForward": "W",
    "MoveBackward": "S",
    "MoveLeft": "A",
    "MoveRight": "D",
    "Jump": "SpaceBar",
    "Charge": "LeftMouseButton",
    "Slide": "LeftShift",
    "PrimaryFire": "LeftMouseButton",
    "SecondaryFire": "RightMouseButton",
    "Reload": "R",
    "AbilityOne": "F",
    "AbilityTwo": "E",
    "Ultimate": "Q",
    "Ping": "MiddleMouseButton",
    "Sticker": "Y",
    "ToggleScoreboard": "Tab",
    "ToggleBuyMenu": "B",
    "ToggleMenu": "Escape"
}

def load_control_settings():
    settings = dict(DEFAULT_SETTINGS)
    
    # 1. Read GameUserSettings.ini
    if os.path.exists(GAME_USER_SETTINGS_INI):
        try:
            with open(GAME_USER_SETTINGS_INI, "r", encoding="utf-8", errors="ignore") as f:
                content = f.read()
            
            m = re.search(r"MouseSensitivity=([0-9.]+)", content)
            if m: settings["MouseSensitivity"] = float(m.group(1))
            
            m = re.search(r"ControllerSensitivity=([0-9.]+)", content)
            if m: settings["ControllerSensitivity"] = float(m.group(1))
            
            # SWUserSettings bInvertMouseY: in natural game config, bInvertMouseY=False produces the natural vertical inversion
            m = re.search(r"bInvertMouseY=(True|False)", content)
            if m: settings["bInvertMouseY"] = (m.group(1) == "False")
            
            m = re.search(r"bInvertMouseX=(True|False)", content)
            if m: settings["bInvertMouseX"] = (m.group(1) == "True")

            m = re.search(r"bInvertControllerY=(True|False)", content)
            if m: settings["bInvertControllerY"] = (m.group(1) == "True")

            m = re.search(r"bInvertControllerX=(True|False)", content)
            if m: settings["bInvertControllerX"] = (m.group(1) == "True")
            
            m = re.search(r"GamepadMoveStickDeadZone=([0-9.]+)", content)
            if m: settings["GamepadMoveStickDeadZone"] = float(m.group(1))
            
            m = re.search(r"GamepadLookStickDeadZone=([0-9.]+)", content)
            if m: settings["GamepadLookStickDeadZone"] = float(m.group(1))
            
            m = re.search(r"bToggleSlimeForm=(True|False)", content)
            if m: settings["bToggleSlimeForm"] = (m.group(1) == "True")
            
            m = re.search(r"bToggleSlimeCharge=(True|False)", content)
            if m: settings["bToggleSlimeCharge"] = (m.group(1) == "True")
        except Exception as e:
            print(f"Notice: Failed to parse GameUserSettings.ini: {e}")

    # 2. Read Input.ini for custom keybinds
    if os.path.exists(INPUT_INI):
        try:
            with open(INPUT_INI, "r", encoding="utf-8", errors="ignore") as f:
                lines = f.readlines()
            seen_actions = set()
            for line in lines:
                line = line.strip()
                # Parse ActionMappings
                m = re.search(r'ActionName="([^"]+)"[^)]*Key=([A-Za-z0-9_]+)', line)
                if m:
                    act, key = m.group(1), m.group(2)
                    if not key.startswith("Gamepad_") and act in settings and act not in seen_actions:
                        settings[act] = key
                        seen_actions.add(act)
                # Parse AxisMappings
                m = re.search(r'AxisName="([^"]+)"[^)]*Scale=([0-9.-]+)[^)]*Key=([A-Za-z0-9_]+)', line)
                if m:
                    axis, scale, key = m.group(1), float(m.group(2)), m.group(3)
                    if axis == "MoveForward":
                        if scale > 0 and not key.startswith("Gamepad_"): settings["MoveForward"] = key
                        elif scale < 0 and not key.startswith("Gamepad_"): settings["MoveBackward"] = key
                    elif axis == "MoveRight":
                        if scale > 0 and not key.startswith("Gamepad_"): settings["MoveRight"] = key
                        elif scale < 0 and not key.startswith("Gamepad_"): settings["MoveLeft"] = key
                    elif axis == "LookUp" and key == "MouseY":
                        settings["bInvertMouseY"] = (scale < 0)
                    elif axis == "Turn" and key == "MouseX":
                        settings["bInvertMouseX"] = (scale < 0)
        except Exception as e:
            print(f"Notice: Failed to parse Input.ini: {e}")

    return settings

def save_control_settings(settings):
    os.makedirs(SAVED_CONFIG_DIR, exist_ok=True)
    
    # 1. Update GameUserSettings.ini
    gus_lines = []
    if os.path.exists(GAME_USER_SETTINGS_INI):
        with open(GAME_USER_SETTINGS_INI, "r", encoding="utf-8", errors="ignore") as f:
            gus_lines = f.readlines()
    
    keys_to_filter = [
        "MouseSensitivity=", "ControllerSensitivity=", "bInvertMouseY=", "bInvertMouseX=",
        "bInvertControllerY=", "bInvertControllerX=", "GamepadMoveStickDeadZone=", "GamepadLookStickDeadZone=",
        "bToggleSlimeForm=", "bToggleSlimeCharge="
    ]
    
    new_gus_lines = []
    in_user_settings = False
    added_settings = False
    
    # Natural game setting: bInvertMouseY=False in SWUserSettings causes natural vertical inversion
    sw_invert_mouse_y = 'False' if settings.get('bInvertMouseY', True) else 'True'
    sw_invert_ctrl_y = 'True' if settings.get('bInvertControllerY', False) else 'False'
    sw_invert_mouse_x = 'True' if settings.get('bInvertMouseX', False) else 'False'
    sw_invert_ctrl_x = 'True' if settings.get('bInvertControllerX', False) else 'False'

    for line in gus_lines:
        trimmed = line.strip()
        if trimmed.startswith("[/Script/GASShooter.SWUserSettings]"):
            in_user_settings = True
            new_gus_lines.append(line)
            # Inject settings right after header
            new_gus_lines.append(f"MouseSensitivity={float(settings.get('MouseSensitivity', 0.50)):.6f}\n")
            new_gus_lines.append(f"ControllerSensitivity={float(settings.get('ControllerSensitivity', 0.50)):.6f}\n")
            new_gus_lines.append(f"bInvertMouseY={sw_invert_mouse_y}\n")
            new_gus_lines.append(f"bInvertMouseX={sw_invert_mouse_x}\n")
            new_gus_lines.append(f"bInvertControllerY={sw_invert_ctrl_y}\n")
            new_gus_lines.append(f"bInvertControllerX={sw_invert_ctrl_x}\n")
            new_gus_lines.append(f"GamepadMoveStickDeadZone={float(settings.get('GamepadMoveStickDeadZone', 0.15)):.6f}\n")
            new_gus_lines.append(f"GamepadLookStickDeadZone={float(settings.get('GamepadLookStickDeadZone', 0.25)):.6f}\n")
            new_gus_lines.append(f"bToggleSlimeForm={'True' if settings.get('bToggleSlimeForm', False) else 'False'}\n")
            new_gus_lines.append(f"bToggleSlimeCharge={'True' if settings.get('bToggleSlimeCharge', False) else 'False'}\n")
            added_settings = True
            continue
        elif trimmed.startswith("["):
            in_user_settings = False
            
        if in_user_settings and any(trimmed.startswith(k) for k in keys_to_filter):
            continue
        new_gus_lines.append(line)
        
    if not added_settings:
        new_gus_lines.append("\n[/Script/GASShooter.SWUserSettings]\n")
        new_gus_lines.append(f"MouseSensitivity={float(settings.get('MouseSensitivity', 0.50)):.6f}\n")
        new_gus_lines.append(f"ControllerSensitivity={float(settings.get('ControllerSensitivity', 0.50)):.6f}\n")
        new_gus_lines.append(f"bInvertMouseY={sw_invert_mouse_y}\n")
        new_gus_lines.append(f"bInvertMouseX={sw_invert_mouse_x}\n")
        new_gus_lines.append(f"bInvertControllerY={sw_invert_ctrl_y}\n")
        new_gus_lines.append(f"bInvertControllerX={sw_invert_ctrl_x}\n")
        new_gus_lines.append(f"GamepadMoveStickDeadZone={float(settings.get('GamepadMoveStickDeadZone', 0.15)):.6f}\n")
        new_gus_lines.append(f"GamepadLookStickDeadZone={float(settings.get('GamepadLookStickDeadZone', 0.25)):.6f}\n")
        new_gus_lines.append(f"bToggleSlimeForm={'True' if settings.get('bToggleSlimeForm', False) else 'False'}\n")
        new_gus_lines.append(f"bToggleSlimeCharge={'True' if settings.get('bToggleSlimeCharge', False) else 'False'}\n")

    with open(GAME_USER_SETTINGS_INI, "w", encoding="utf-8") as f:
        f.writelines(new_gus_lines)

    # 2. Preserve console history if present in existing Input.ini
    console_history = []
    if os.path.exists(INPUT_INI):
        try:
            with open(INPUT_INI, "r", encoding="utf-8", errors="ignore") as f:
                c_lines = f.readlines()
            in_console = False
            for cl in c_lines:
                cl_trim = cl.strip()
                if cl_trim.startswith("[/Script/Engine.Console]"):
                    in_console = True
                    console_history.append(cl)
                elif cl_trim.startswith("["):
                    in_console = False
                elif in_console:
                    console_history.append(cl)
        except Exception:
            pass

    # 3. Calculate exact scales:
    # Left/Right Normal: Turn Scale = 1.000000, LookRight Scale = 1.000000, bInvert=False
    # Up/Down Inverted (Game's Natural Default): LookUp Scale = -1.000000, bInvert=False
    lookup_scale = "-1.000000" if settings.get('bInvertMouseY', True) else "1.000000"
    turn_scale = "-1.000000" if settings.get('bInvertMouseX', False) else "1.000000"
    invert_axis_y = "True" if not settings.get('bInvertMouseY', True) else "False"
    invert_axis_x = "True" if settings.get('bInvertMouseX', False) else "False"

    lookup_pad_scale = "-1.000000" if settings.get('bInvertControllerY', False) else "1.000000"
    turn_pad_scale = "-1.000000" if settings.get('bInvertControllerX', False) else "1.000000"

    input_lines = [
        "; SLiMECORE Custom Input Overrides\n",
        "[/Script/Engine.InputSettings]\n",
        "-AxisConfig=(AxisKeyName=\"MouseX\")\n",
        "-AxisConfig=(AxisKeyName=\"MouseY\")\n",
        "-AxisConfig=(AxisKeyName=\"Mouse2D\")\n",
        f"+AxisConfig=(AxisKeyName=\"MouseX\",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_x}))\n",
        f"+AxisConfig=(AxisKeyName=\"MouseY\",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_y}))\n",
        f"+AxisConfig=(AxisKeyName=\"Mouse2D\",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_y}))\n",
        f"+ActionMappings=(ActionName=\"Jump\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Jump', 'SpaceBar')})\n",
        "+ActionMappings=(ActionName=\"Jump\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_FaceButton_Bottom)\n",
        f"+ActionMappings=(ActionName=\"PrimaryFire\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('PrimaryFire', 'LeftMouseButton')})\n",
        "+ActionMappings=(ActionName=\"PrimaryFire\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=LeftBracket)\n",
        "+ActionMappings=(ActionName=\"PrimaryFire\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_RightTrigger)\n",
        f"+ActionMappings=(ActionName=\"SecondaryFire\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('SecondaryFire', 'RightMouseButton')})\n",
        "+ActionMappings=(ActionName=\"SecondaryFire\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_RightShoulder)\n",
        f"+ActionMappings=(ActionName=\"Reload\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Reload', 'R')})\n",
        "+ActionMappings=(ActionName=\"Reload\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_FaceButton_Left)\n",
        f"+ActionMappings=(ActionName=\"ActiveReload\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Reload', 'R')})\n",
        "+ActionMappings=(ActionName=\"ActiveReload\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_FaceButton_Left)\n",
        f"+ActionMappings=(ActionName=\"Slide\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Slide', 'LeftShift')})\n",
        "+ActionMappings=(ActionName=\"Slide\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=LeftControl)\n",
        "+ActionMappings=(ActionName=\"Slide\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_LeftTrigger)\n",
        f"+ActionMappings=(ActionName=\"Charge\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Charge', 'LeftMouseButton')})\n",
        "+ActionMappings=(ActionName=\"Charge\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=RightMouseButton)\n",
        "+ActionMappings=(ActionName=\"Charge\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=ThumbMouseButton)\n",
        "+ActionMappings=(ActionName=\"Charge\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_RightTrigger)\n",
        f"+ActionMappings=(ActionName=\"AbilityOne\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('AbilityOne', 'F')})\n",
        "+ActionMappings=(ActionName=\"AbilityOne\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_FaceButton_Left)\n",
        f"+ActionMappings=(ActionName=\"AbilityTwo\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('AbilityTwo', 'E')})\n",
        "+ActionMappings=(ActionName=\"AbilityTwo\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_LeftShoulder)\n",
        f"+ActionMappings=(ActionName=\"Ultimate\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Ultimate', 'Q')})\n",
        "+ActionMappings=(ActionName=\"Ultimate\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_FaceButton_Top)\n",
        f"+ActionMappings=(ActionName=\"Ping\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Ping', 'MiddleMouseButton')})\n",
        "+ActionMappings=(ActionName=\"Ping\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=G)\n",
        "+ActionMappings=(ActionName=\"Ping\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_DPad_Left)\n",
        f"+ActionMappings=(ActionName=\"Sticker\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('Sticker', 'Y')})\n",
        "+ActionMappings=(ActionName=\"Sticker\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_DPad_Right)\n",
        f"+ActionMappings=(ActionName=\"ToggleScoreboard\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('ToggleScoreboard', 'Tab')})\n",
        "+ActionMappings=(ActionName=\"ToggleScoreboard\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_Special_Left)\n",
        f"+ActionMappings=(ActionName=\"ToggleBuyMenu\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('ToggleBuyMenu', 'B')})\n",
        "+ActionMappings=(ActionName=\"ToggleBuyMenu\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_DPad_Up)\n",
        f"+ActionMappings=(ActionName=\"ToggleMenu\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key={settings.get('ToggleMenu', 'Escape')})\n",
        "+ActionMappings=(ActionName=\"ToggleMenu\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=F10)\n",
        "+ActionMappings=(ActionName=\"ToggleMenu\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_Special_Right)\n",
        "+ActionMappings=(ActionName=\"TextChat\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Enter)\n",
        "+ActionMappings=(ActionName=\"TextChat\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Gamepad_DPad_Down)\n",
        "+ActionMappings=(ActionName=\"ToggleBuyPhaseReady\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=X)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_One\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=One)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_Two\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Two)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_Three\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Three)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_Four\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Four)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_Five\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Five)\n",
        "+ActionMappings=(ActionName=\"FollowPlayer_Six\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=Six)\n",
        "+ActionMappings=(ActionName=\"FollowNextPlayer\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=LeftMouseButton)\n",
        "+ActionMappings=(ActionName=\"FollowNextPlayer\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=N)\n",
        "+ActionMappings=(ActionName=\"FollowPreviousPlayer\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=P)\n",
        "+ActionMappings=(ActionName=\"ToggleFollowPlayer\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=RightMouseButton)\n",
        "+ActionMappings=(ActionName=\"ToggleFollowPlayer\",bShift=False,bCtrl=False,bAlt=False,bCmd=False,Key=M)\n",
        f"+AxisMappings=(AxisName=\"MoveForward\",Scale=1.000000,Key={settings.get('MoveForward', 'W')})\n",
        f"+AxisMappings=(AxisName=\"MoveForward\",Scale=-1.000000,Key={settings.get('MoveBackward', 'S')})\n",
        "+AxisMappings=(AxisName=\"MoveForward\",Scale=2.000000,Key=Gamepad_LeftY)\n",
        f"+AxisMappings=(AxisName=\"MoveRight\",Scale=-1.000000,Key={settings.get('MoveLeft', 'A')})\n",
        f"+AxisMappings=(AxisName=\"MoveRight\",Scale=1.000000,Key={settings.get('MoveRight', 'D')})\n",
        "+AxisMappings=(AxisName=\"MoveRight\",Scale=2.000000,Key=Gamepad_LeftX)\n",
        f"+AxisMappings=(AxisName=\"LookRight\",Scale={turn_scale},Key=MouseX)\n",
        f"+AxisMappings=(AxisName=\"LookRight\",Scale={turn_pad_scale},Key=Gamepad_RightX)\n",
        "+AxisMappings=(AxisName=\"LookRight\",Scale=-1.500000,Key=Left)\n",
        "+AxisMappings=(AxisName=\"LookRight\",Scale=1.500000,Key=Right)\n",
        f"+AxisMappings=(AxisName=\"LookUp\",Scale={lookup_scale},Key=MouseY)\n",
        f"+AxisMappings=(AxisName=\"LookUpRate\",Scale={lookup_pad_scale},Key=Gamepad_RightY)\n",
        f"+AxisMappings=(AxisName=\"Turn\",Scale={turn_scale},Key=MouseX)\n",
        f"+AxisMappings=(AxisName=\"TurnRate\",Scale={turn_pad_scale},Key=Gamepad_RightX)\n",
        "+AxisMappings=(AxisName=\"TurnRate\",Scale=-1.500000,Key=Left)\n",
        "+AxisMappings=(AxisName=\"TurnRate\",Scale=1.500000,Key=Right)\n",
        "+AxisMappings=(AxisName=\"SpectatorMoveUp\",Scale=1.000000,Key=E)\n",
        "+AxisMappings=(AxisName=\"SpectatorMoveUp\",Scale=-1.000000,Key=Q)\n",
        "\n[/Script/Engine.PlayerInput]\n",
        "+DebugExecBindings=(Key=F1,Command=\"CHEAT_SetInputModeGameOnly; ResetIgnoreMoveInput; ResetIgnoreLookInput; CHEAT_SetTeam 0\")\n",
        "+DebugExecBindings=(Key=F2,Command=\"CHEAT_SkipRoundState\")\n",
        "+DebugExecBindings=(Key=F3,Command=\"CHEAT_ToggleCooldowns; CHEAT_SetInputModeGameOnly\")\n",
        "+DebugExecBindings=(Key=F4,Command=\"CHEAT_ToggleSpectate\")\n",
        "+DebugExecBindings=(Key=F5,Command=\"CHEAT_SetInputModeGameOnly; ResetIgnoreMoveInput; ResetIgnoreLookInput\")\n",
        "+DebugExecBindings=(Key=F6,Command=\"CHEAT_EndCurrentMatchState; CHEAT_SkipRoundState; CHEAT_SetInputModeGameOnly\")\n",
        "+DebugExecBindings=(Key=F7,Command=\"CHEAT_Suicide\")\n",
        "+DebugExecBindings=(Key=F8,Command=\"CHEAT_ShowSessionsPanel\")\n",
        "+DebugExecBindings=(Key=F9,Command=\"CHEAT_AddBotsToMatch\")\n",
        "+DebugExecBindings=(Key=F12,Command=\"CHEAT_ToggleAutoWalk\")\n"
    ]
    
    if console_history:
        input_lines.append("\n")
        input_lines.extend(console_history)

    with open(INPUT_INI, "w", encoding="utf-8") as f:
        f.writelines(input_lines)

    # 4. Also update DefaultInput.ini so changes persist across all game runs & client flushes
    default_input_ini = os.path.join(GAME_ROOT, "GASShooter", "Config", "DefaultInput.ini")
    if os.path.exists(default_input_ini):
        try:
            with open(default_input_ini, "r", encoding="utf-8", errors="ignore") as f:
                d_lines = f.readlines()
            
            new_d_lines = []
            for dl in d_lines:
                if 'AxisName="LookUp"' in dl and 'Key=MouseY' in dl:
                    new_d_lines.append(f'+AxisMappings=(AxisName="LookUp",Scale={lookup_scale},Key=MouseY)\n')
                elif 'AxisName="LookRight"' in dl and 'Key=MouseX' in dl:
                    new_d_lines.append(f'+AxisMappings=(AxisName="LookRight",Scale={turn_scale},Key=MouseX)\n')
                elif 'AxisName="Turn"' in dl and 'Key=MouseX' in dl:
                    new_d_lines.append(f'+AxisMappings=(AxisName="Turn",Scale={turn_scale},Key=MouseX)\n')
                elif 'AxisKeyName="MouseX"' in dl and 'AxisProperties=' in dl:
                    new_d_lines.append(f'+AxisConfig=(AxisKeyName="MouseX",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_x}))\n')
                elif 'AxisKeyName="MouseY"' in dl and 'AxisProperties=' in dl:
                    new_d_lines.append(f'+AxisConfig=(AxisKeyName="MouseY",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_y}))\n')
                elif 'AxisKeyName="Mouse2D"' in dl and 'AxisProperties=' in dl:
                    new_d_lines.append(f'+AxisConfig=(AxisKeyName="Mouse2D",AxisProperties=(DeadZone=0.000000,Sensitivity=0.070000,Exponent=1.000000,bInvert={invert_axis_y}))\n')
                else:
                    new_d_lines.append(dl)
                    
            with open(default_input_ini, "w", encoding="utf-8") as f:
                f.writelines(new_d_lines)
        except Exception as e:
            print(f"Notice: Failed to update DefaultInput.ini: {e}")


AVAILABLE_HEROES = {
    "Basil": {
        "name": "Basil",
        "title": "Heavy Support / Tank",
        "aliases": ["basil"],
        "asset": "/Game/Characters/Heroes/Basil/PawnData_Basil.PawnData_Basil",
        "pawn_class": "/Game/Characters/Heroes/Basil/BP_Basil.BP_Basil_C"
    },
    "Calico": {
        "name": "Calico",
        "title": "Stealth / Assassin",
        "aliases": ["calico"],
        "asset": "/Game/Characters/Heroes/Calico/PawnData_Calico.PawnData_Calico",
        "pawn_class": "/Game/Characters/Heroes/Calico/BP_Calico.BP_Calico_C"
    },
    "Knight": {
        "name": "Claypool (Knight)",
        "title": "Frontline Tank",
        "aliases": ["knight", "claypool", "cilantro"],
        "asset": "/Game/Characters/Heroes/Cilantro/PawnData_Knight.PawnData_Knight",
        "pawn_class": "/Game/Characters/Heroes/Cilantro/BP_Knight.BP_Knight_C"
    },
    "Scanner": {
        "name": "Scanner",
        "title": "Recon Tracker",
        "aliases": ["scanner"],
        "asset": "/Game/Characters/Heroes/Scanner/PawnData_Scanner.PawnData_Scanner",
        "pawn_class": "/Game/Characters/Heroes/Scanner/BP_Scanner.BP_Scanner_C"
    },
    "Operator": {
        "name": "Operator",
        "title": "Tactical Marksman",
        "aliases": ["operator"],
        "asset": "/Game/Characters/Heroes/Operator/PawnData_Operator.PawnData_Operator",
        "pawn_class": "/Game/Characters/Heroes/Operator/BP_Operator_Eh.BP_Operator_Eh_C"
    },
    "Toxic": {
        "name": "Fugu (Toxic)",
        "title": "Area Denial Chemist",
        "aliases": ["toxic", "fugu"],
        "asset": "/Game/Characters/Heroes/ToxicPersonality/PawnData_ToxicPersonality.PawnData_ToxicPersonality",
        "pawn_class": "/Game/Characters/Heroes/ToxicPersonality/BP_Toxic.BP_Toxic_C"
    },
    "Selector": {
        "name": "Hatch / Nova",
        "title": "Tactical Mage",
        "aliases": ["selector", "nova", "hatch"],
        "asset": "/Game/Characters/Heroes/Selector/PawnData_Selector.PawnData_Selector",
        "pawn_class": "/Game/Characters/Heroes/Selector/BP_Selector.BP_Selector_C"
    },
    "Arms": {
        "name": "Arms",
        "title": "Heavy Brawler",
        "aliases": ["arms"],
        "asset": "/Game/Characters/Heroes/Arms/PawnData_Arms.PawnData_Arms",
        "pawn_class": "/Game/Characters/Heroes/Arms/BP_Arms_Eh.BP_Arms_Eh_C"
    },
    "Buster": {
        "name": "Pop (Buster)",
        "title": "Demolition Expert",
        "aliases": ["buster", "pop"],
        "asset": "/Game/Characters/Heroes/Buster/PawnData_Buster.PawnData_Buster",
        "pawn_class": "/Game/Characters/Heroes/Buster/BP_Buster_Eh.BP_Buster_Eh_C"
    },
    "Anise": {
        "name": "Anise (Vandal)",
        "title": "Vandal Striker",
        "aliases": ["anise", "vandal"],
        "asset": "/Game/Characters/Heroes/Anise/PawnData_Anise.PawnData_Anise",
        "pawn_class": "/Game/Characters/Heroes/Anise/BP_Anise.BP_Anise_C"
    },
    "Marker": {
        "name": "Marker",
        "title": "Experimental",
        "aliases": ["marker"],
        "asset": "/Game/Characters/Heroes/Marker/PawnData_Marker.PawnData_Marker",
        "pawn_class": "/Game/Characters/Heroes/Marker/BP_Marker.BP_Marker_C"
    },
    "Glutton": {
        "name": "Glutton",
        "title": "Experimental",
        "aliases": ["glutton"],
        "asset": "/Game/Characters/Heroes/Glutton/PawnData_Glutton.PawnData_Glutton",
        "pawn_class": "/Game/Characters/Heroes/Glutton/BP_Glutton.BP_Glutton_C"
    },
    "Juno": {
        "name": "Juno",
        "title": "Fugu Skin / Slime Striker",
        "aliases": ["juno"],
        "asset": "/Game/Characters/Heroes/Juno/PawnData_Juno.PawnData_Juno",
        "pawn_class": "/Game/Characters/Heroes/Juno/BP_Juno.BP_Juno_C"
    }
}

def _match_hero(query):
    if not query:
        return None, None
    q = query.strip().lower()
    # Exact key or alias match first
    for k, v in AVAILABLE_HEROES.items():
        if k.lower() == q or q in v.get("aliases", []) or v["name"].lower() == q:
            return k, v
    # Prefix / substring match (handles formats like "Claypool (Knight) (Melee Defender)")
    q_base = q.split("(")[0].strip()
    for k, v in AVAILABLE_HEROES.items():
        if q_base and (q_base == k.lower() or q_base in v.get("aliases", []) or q_base in v["name"].lower()):
            return k, v
    for k, v in AVAILABLE_HEROES.items():
        if q in v["name"].lower() or q in v["title"].lower():
            return k, v
    return None, None

def get_current_hero():
    # 1. Check Saved/SaveGames/SelectedHero.txt first
    save_hero_file = os.path.join(GAME_ROOT, "GASShooter", "Saved", "SaveGames", "SelectedHero.txt")
    if os.path.exists(save_hero_file):
        try:
            with open(save_hero_file, "r", encoding="utf-8") as f:
                saved_name = f.read().strip()
            k, data = _match_hero(saved_name)
            if k:
                return k, data
        except Exception:
            pass

    # 2. Check DefaultGame.ini
    default_game_ini = os.path.join(GAME_ROOT, "GASShooter", "Config", "DefaultGame.ini")
    if os.path.exists(default_game_ini):
        with open(default_game_ini, "r", encoding="utf-8", errors="ignore") as f:
            for line in f:
                if line.strip().startswith("DefaultPawnData="):
                    val = line.strip().split("=", 1)[1]
                    for key, data in AVAILABLE_HEROES.items():
                        if data["asset"].lower() == val.lower():
                            return key, data

    # 3. Read directly from patched GASShooterClient-Win64-Test.exe binary at 0xa5a6020
    exe_path = os.path.join(GAME_ROOT, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe")
    if os.path.exists(exe_path):
        try:
            with open(exe_path, "rb") as f:
                f.seek(0xa5a6020)
                raw = f.read(144)
                bin_str = raw.decode("utf-16le", errors="ignore").split("\x00")[0]
                if bin_str:
                    for key, data in AVAILABLE_HEROES.items():
                        if data["asset"].lower() in bin_str.lower() or bin_str.lower() in data["asset"].lower():
                            return key, data
        except Exception:
            pass

    return "Basil", AVAILABLE_HEROES["Basil"]

def restore_normal_ai_mode():
    """Restores BP_ModeComponent_AddAI.uexp (5 bots + 1 player) and DA_SiegeConfig.uexp (50s/10s timers) for normal Play vs AI mode."""
    mode_variants = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants")
    addai_uexp = os.path.join(mode_variants, "BP_ModeComponent_AddAI.uexp")
    addai_bak = addai_uexp + ".bak"
    siege_cfg_uexp = os.path.join(mode_variants, "DA_SiegeConfig.uexp")
    siege_cfg_bak = siege_cfg_uexp + ".bak"

    try:
        if os.path.exists(addai_bak):
            shutil.copy2(addai_bak, addai_uexp)
        elif os.path.exists(addai_uexp):
            with open(addai_uexp, "rb") as f:
                data = bytearray(f.read())
            if len(data) >= 0xd3a and data[0xd35] == 0x1d and data[0xd36] in (0x00, 0x01) and data[0xd37:0xd3a] == b"\x00\x00\x00":
                if data[0xd36] != 0x01:
                    data[0xd36] = 0x01
                    with open(addai_uexp, "wb") as f:
                        f.write(data)
    except Exception:
        pass

    try:
        if os.path.exists(siege_cfg_bak):
            shutil.copy2(siege_cfg_bak, siege_cfg_uexp)
        elif os.path.exists(siege_cfg_uexp):
            with open(siege_cfg_uexp, "rb") as f:
                cfg = bytearray(f.read())
            if len(cfg) >= 0x90:
                cfg[0x72:0x76] = struct.pack("<f", 50.0)
                cfg[0x8c:0x90] = struct.pack("<f", 10.0)
                with open(siege_cfg_uexp, "wb") as f:
                    f.write(cfg)
    except Exception:
        pass


def set_current_hero(hero_key_or_name):
    restore_normal_ai_mode()
    target_key, target_data = _match_hero(hero_key_or_name)
    if not target_data:
        return False, f"Unknown hero: {hero_key_or_name}"

    # Patch BP_GameMode_Siege.uexp so offline/VS AI match assigns the chosen hero to player slot 0
    siege_hero_bytes = {
        "selector": bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "nova":     bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "hatch":    bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "toxic":    bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "fugu":     bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
        "basil":    bytes.fromhex("01 00 00 00 00 00 00 00 2d 00 00 00 00 00 00 00 00 00 00 00"),
        "arms":     bytes.fromhex("01 00 00 00 00 00 00 00 2d 00 00 00 00 00 00 00 00 00 00 00"),
        "calico":   bytes.fromhex("02 00 00 00 00 00 00 00 2e 00 00 00 00 00 00 00 00 00 00 00"),
        "knight":   bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "claypool": bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "cilantro": bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "buster":   bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "pop":      bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00"),
        "scanner":  bytes.fromhex("04 00 00 00 00 00 00 00 30 00 00 00 00 00 00 00 00 00 00 00"),
        "operator": bytes.fromhex("04 00 00 00 00 00 00 00 30 00 00 00 00 00 00 00 00 00 00 00"),
        "anise":    bytes.fromhex("00 00 00 00 00 00 00 00 2c 00 00 00 00 00 00 00 00 00 00 00"),
        "vandal":   bytes.fromhex("00 00 00 00 00 00 00 00 2c 00 00 00 00 00 00 00 00 00 00 00"),
        "marker":   bytes.fromhex("02 00 00 00 00 00 00 00 2e 00 00 00 00 00 00 00 00 00 00 00"),
        "glutton":  bytes.fromhex("01 00 00 00 00 00 00 00 2d 00 00 00 00 00 00 00 00 00 00 00"),
        "juno":     bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00"),
    }
    target_bytes = siege_hero_bytes.get(target_key.lower()) if target_key else None

    if target_bytes:
        bp_siege_uexp = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "MTRB", "ModeVariants", "BP_GameMode_Siege.uexp")
        if os.path.exists(bp_siege_uexp):
            try:
                with open(bp_siege_uexp, "rb") as f:
                    gm_data = bytearray(f.read())
                # 6 hero slots at 0x182, 20 bytes each
                slots = [0x182 + i * 20 for i in range(6)]
                canonical_heroes = [
                    ("scanner", bytes.fromhex("04 00 00 00 00 00 00 00 30 00 00 00 00 00 00 00 00 00 00 00")),
                    ("knight",  bytes.fromhex("03 00 00 00 00 00 00 00 2f 00 00 00 00 00 00 00 00 00 00 00")),
                    ("anise",   bytes.fromhex("00 00 00 00 00 00 00 00 2c 00 00 00 00 00 00 00 00 00 00 00")),
                    ("basil",   bytes.fromhex("01 00 00 00 00 00 00 00 2d 00 00 00 00 00 00 00 00 00 00 00")),
                    ("calico",  bytes.fromhex("02 00 00 00 00 00 00 00 2e 00 00 00 00 00 00 00 00 00 00 00")),
                    ("nova",    bytes.fromhex("05 00 00 00 00 00 00 00 31 00 00 00 00 00 00 00 00 00 00 00")),
                ]
                other_heroes = [hb for hk, hb in canonical_heroes if hb != target_bytes]
                # Slot 0 = Player (if on Team 1)
                gm_data[slots[0]:slots[0] + 20] = target_bytes
                # Slots 1 & 2 = Team 1 bots
                gm_data[slots[1]:slots[1] + 20] = other_heroes[0]
                gm_data[slots[2]:slots[2] + 20] = other_heroes[1]
                # Slots 3 & 4 = Team 2 bots
                gm_data[slots[3]:slots[3] + 20] = other_heroes[2]
                gm_data[slots[4]:slots[4] + 20] = other_heroes[3]
                # Slot 5 = Player (if on Team 2, e.g. VS AI match)
                gm_data[slots[5]:slots[5] + 20] = target_bytes

                with open(bp_siege_uexp, "wb") as f:
                    f.write(gm_data)
                print(f"[ControlManager] Patched BP_GameMode_Siege.uexp slots 0 and 5 to {target_data['name']}")
            except Exception as e:
                print(f"[ControlManager] Warning: Failed to patch BP_GameMode_Siege.uexp: {e}")

        bp_gamemode_uexp = os.path.join(GAME_ROOT, "GASShooter", "Content", "Gameplay", "Modes", "BP_GameMode.uexp")
        if os.path.exists(bp_gamemode_uexp):
            try:
                with open(bp_gamemode_uexp, "rb") as f:
                    gm_data = bytearray(f.read())
                spectator_bytes = bytes.fromhex("f4 ff ff ff")
                if gm_data[0x2d8:0x2dc] != spectator_bytes:
                    gm_data[0x2d8:0x2dc] = spectator_bytes
                    with open(bp_gamemode_uexp, "wb") as f:
                        f.write(gm_data)
            except Exception:
                pass

    # 3. Patch GASShooterClient-Win64-Test.exe:
    # Universal Hero Unlock (0x61cb710), Class Change (0x61f23b0), and DefaultPawnData path (0xa5a6020)
    exe_path = os.path.join(GAME_ROOT, "GASShooter", "Binaries", "Win64", "GASShooterClient-Win64-Test.exe")
    if os.path.exists(exe_path):
        try:
            asset_str = target_data["asset"]
            if len(asset_str) > 71 and '.' in asset_str:
                asset_str = asset_str.split('.', 1)[0]
            asset_bytes = (asset_str + "\x00").encode("utf-16le")
            if len(asset_bytes) <= 144:
                with open(exe_path, "r+b") as f:
                    # Hook 1: Hero unlock at 0x61cb710 (mov al, 1; ret)
                    f.seek(0x61cb710)
                    f.write(b"\xb0\x01\xc3")
                    # Hook 2: CanChangeClass at 0x61f23b0 (mov al, 1; ret)
                    f.seek(0x61f23b0)
                    f.write(b"\xb0\x01\xc3")
                    # Hook 3: Default PawnData path at 0xa5a6020
                    f.seek(0xa5a6020)
                    f.write(b"\x00" * 144)
                    f.seek(0xa5a6020)
                    f.write(asset_bytes)
                print(f"[ControlManager] Patched GASShooterClient binary DefaultPawnData to {asset_str}")
        except Exception as e:
            print(f"[ControlManager] Warning: Failed to patch GASShooterClient binary: {e}")

    default_game_ini = os.path.join(GAME_ROOT, "GASShooter", "Config", "DefaultGame.ini")
    if os.path.exists(default_game_ini):
        with open(default_game_ini, "r", encoding="utf-8", errors="ignore") as f:
            lines = f.readlines()
        with open(default_game_ini, "w", encoding="utf-8") as f:
            found_data = False
            found_class = False
            for line in lines:
                if line.strip().startswith("DefaultPawnData="):
                    f.write(f"DefaultPawnData={target_data['asset']}\n")
                    found_data = True
                elif line.strip().startswith("DefaultPawnClass="):
                    f.write(f"DefaultPawnClass={target_data['pawn_class']}\n")
                    found_class = True
                else:
                    f.write(line)
            if not found_data:
                f.write(f"\nDefaultPawnData={target_data['asset']}\n")
            if not found_class:
                f.write(f"\n[/Script/Engine.GameModeBase]\nDefaultPawnClass={target_data['pawn_class']}\n")
                f.write(f"\n[/Script/Engine.GameMode]\nDefaultPawnClass={target_data['pawn_class']}\n")
        # Save persistent hero choice
        try:
            save_dir = os.path.join(GAME_ROOT, "GASShooter", "Saved", "SaveGames")
            os.makedirs(save_dir, exist_ok=True)
            with open(os.path.join(save_dir, "SelectedHero.txt"), "w", encoding="utf-8") as sf:
                sf.write(f"{target_data['name']} ({target_data['title']})")
        except Exception:
            pass
        return True, f"Hero switched to: {target_data['name']} ({target_data['title']})"
    return False, "DefaultGame.ini not found"


def restore_default_controls():
    save_control_settings(DEFAULT_SETTINGS)
    print("[ControlManager] All SLiMECORE controls restored: Left/Right Normal, Up/Down Naturally Inverted.")

if __name__ == "__main__":
    if "--restore" in sys.argv:
        restore_default_controls()
        restore_normal_ai_mode()
    elif "--restore-ai" in sys.argv:
        restore_normal_ai_mode()
        print("[ControlManager] Restored normal Play vs AI config (5 bots, default timers).")
    elif "--show" in sys.argv or "--status" in sys.argv:
        s = load_control_settings()
        h_key, h_data = get_current_hero()
        print(f"[ControlManager] Game Root  : {GAME_ROOT}")
        print(f"[ControlManager] Active Hero: {h_data['name']} ({h_data['title']})")
        print("[ControlManager] Active Settings:")
        for k, v in s.items():
            print(f"  {k} = {v}")
    elif "--get-hero" in sys.argv:
        h_key, h_data = get_current_hero()
        print(f"{h_key}: {h_data['name']} ({h_data['title']})")
    elif "--list-heroes" in sys.argv:
        print("Available SLiMECORE Heroes:")
        for k, d in AVAILABLE_HEROES.items():
            print(f"  [{k}] {d['name']} - {d['title']}")
    elif "--set-hero" in sys.argv:
        idx = sys.argv.index("--set-hero")
        if idx + 1 < len(sys.argv):
            target = sys.argv[idx + 1]
            ok, msg = set_current_hero(target)
            print(msg)
            if not ok:
                sys.exit(1)
        else:
            print("[ERROR] Please provide a hero name. Example: python control_manager.py --set-hero Basil")
            sys.exit(1)
    else:
        h_key, h_data = get_current_hero()
        print(f"SLiMECORE Control & Hero Manager (Current Hero: {h_data['name']})")
        print("Usage:")
        print("  python control_manager.py --restore          (Reset all controls to factory defaults)")
        print("  python control_manager.py --show             (Display active controls and hero)")
        print("  python control_manager.py --get-hero         (Display active hero)")
        print("  python control_manager.py --list-heroes      (List all playable heroes)")
        print("  python control_manager.py --set-hero <name>  (Switch active hero to Basil, Calico, Knight, etc.)")
