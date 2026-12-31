#!/usr/bin/env python3
# 生成 LoomShot 一键长截图.shortcut（未签名），内含「截屏时」自动化触发器
import plistlib, uuid, sys

def upper_uuid():
    return str(uuid.uuid4()).upper()

NAME = "LoomShot 一键长截图"

root = {
    "WFWorkflowIcon": {
        "WFWorkflowIconGlyphNumber": 59422,   # 截图/长图类 glyph
        "WFWorkflowIconStartColor": 4288588031,  # 橙色 FF9F0AFF
    },
    "WFWorkflowActions": [
        {
            "WFWorkflowActionIdentifier": "com.luqingzi.loomshot.GetLongScreenshotIntent",
            "WFWorkflowActionParameters": {
                "UUID": upper_uuid(),
                "AppIntentDescriptor": {
                    "BlessedAppIntent": False if False else None,
                },
            },
        }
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
            "WFTriggerSerializedParameters": {
                "ScreenshotLocations": ["photos"],
            },
            "WFTriggerUUID": upper_uuid(),
        }
    ],
}
# 清理 None
root["WFWorkflowActions"][0]["WFWorkflowActionParameters"]["AppIntentDescriptor"] = {
    "BundleIdentifier": "com.luqingzi.loomshot",
    "AppIntentIdentifier": "GetLongScreenshotIntent",
    "Name": "LoomShot",
    "TeamIdentifier": "0000000000",
}

out = sys.argv[1] if len(sys.argv) > 1 else "LoomShot一键长截图.shortcut"
with open(out, "wb") as f:
    plistlib.dump(root, f, fmt=plistlib.FMT_XML, sort_keys=True)
print("wrote", out, len(open(out, "rb").read()))
