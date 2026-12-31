#!/usr/bin/env python3
# 生成 LoomShot 一键长截图.shortcut（未签名）：
#   截屏触发的自动化 → 获取长截图 → 找「LoomShot 原图」相册的照片 → 删除照片
# 删除交给快捷指令的「删除照片」动作，配合系统「允许删除时无须确认」即可静默清理原截图。
import plistlib, uuid, sys

def U():
    return str(uuid.uuid4()).upper()

intent_uuid = U()
find_uuid = U()
delete_uuid = U()
trigger_uuid = U()

ALBUM = "LoomShot 原图"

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
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.filter.photos",
            "WFWorkflowActionParameters": {
                "UUID": find_uuid,
                "WFContentItemFilter": {
                    "Value": {
                        "WFActionParameterFilterPrefix": 1,
                        "WFContentPredicateBoundedDate": False,
                        "WFActionParameterFilterTemplates": [
                            {
                                "Operator": 4,
                                "Property": "Album",
                                "Removable": True,
                                "Values": {"String": ALBUM, "Unit": 4},
                            }
                        ],
                    },
                    "WFSerializationType": "WFContentPredicateTableTemplate",
                },
                "WFContentItemSortProperty": "Date Taken",
                "WFContentItemSortOrder": "Latest First",
            },
        },
        {
            "WFWorkflowActionIdentifier": "is.workflow.actions.deletephotos",
            "WFWorkflowActionParameters": {
                "UUID": delete_uuid,
                "photos": {
                    "Value": {
                        "OutputName": "Photos",
                        "OutputUUID": find_uuid,
                        "Type": "ActionOutput",
                    },
                    "WFSerializationType": "WFTextTokenAttachment",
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
