#!/usr/bin/env python3
# 生成 LoomShot 一键长截图.shortcut（未签名）：
#   截屏触发的自动化 → 获取长截图
# 安全说明（v1.3.3）：快捷指令只负责触发拼接，绝不包含任何「删除照片」动作。
# 旧版本里的「寻找相簿 → 删除照片」因相册筛选条件在 iOS 上不生效，曾把整个相册删掉，已彻底移除。
import plistlib, uuid, sys

def U():
    return str(uuid.uuid4()).upper()

intent_uuid = U()
trigger_uuid = U()

root = {
    "WFWorkflowIcon": {
        "WFWorkflowIconGlyphNumber": 59422,
        "WFWorkflowIconStartColor": 4288588031,  # 橙色 FF9F0AFF
    },
    "WFWorkflowActions": [
        {
            "WFWorkflowActionIdentifier": "com.luqingzi.loomshot.GetLongScreenshotIntent",
            "WFWorkflowActionParameters": {
                "UUID": intent_uuid,
                "AppIntentDescriptor": {
                    "BundleIdentifier": "com.luqingzi.loomshot",
                    "AppIntentIdentifier": "GetLongScreenshotIntent",
                    "Name": "LoomShot",
                    "TeamIdentifier": "0000000000",
                },
            },
        },
    ],
    "WFWorkflowClientVersion": "5114.0.8.3",
    "WFWorkflowMinimumClientVersion": 900,
    "WFWorkflowMinimumClientVersionString": "900",
    "WFWorkflowImportQuestions": [],
    "WFWorkflowTypes": [],
    "WFWorkflowInputContentItemClasses": [],
    "WFWorkflowOutputContentItemClasses": [],
    "WFWorkflowHasShortcutInputVariables": False,
    "WFWorkflowHasOutputFallback": False,
    "WFWorkflowTriggers": [
        {
            "WFTriggerIdentifier": "WFScreenshotTrigger",
            "WFTriggerSerializedParameters": {"ScreenshotLocations": ["photos"]},
            "WFTriggerUUID": trigger_uuid,
        }
    ],
}

out = sys.argv[1] if len(sys.argv) > 1 else "LoomShot一键长截图.shortcut"
with open(out, "wb") as f:
    plistlib.dump(root, f, fmt=plistlib.FMT_XML, sort_keys=True)
print("wrote", out, len(open(out, "rb").read()))
