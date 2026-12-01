#!/usr/bin/env python3
"""فحوص ثابتة على الشيفرة قبل البناء:
- لا يُفتح أي رابط خارج التطبيق (سفاري أو تطبيقات أخرى) ولا توجد مشاركة للنظام أو منتقي ملفات.
- لا يظهر اسم المطوّر الحقيقي في المستودع.
- ملفات الأصوات موجودة.
- نصوص الواجهة العربية خالية من ضمير المتكلم.
"""
import pathlib
import re
import sys

root = pathlib.Path(__file__).resolve().parent.parent
src = root / "ios" / "NexusTerm"
errors = []

forbidden = [
    "UIApplication.shared.open", "SFSafariViewController", "openURL(", "Link(destination",
    "forExporting", "exportDocument", "fileImporter", "fileExporter", "ShareLink",
    "UIActivityViewController", "QLPreviewController", "UIFileSharingEnabled",
    "LSSupportsOpeningDocumentsInPlace",
]
swift_files = list(src.rglob("*.swift"))
for f in swift_files:
    text = f.read_text(encoding="utf-8")
    # منتقي المستندات مسموح للاستيراد كنسخة فقط
    for m in re.finditer(r"UIDocumentPickerViewController\(([^)]*)\)", text):
        if "forOpeningContentTypes" not in m.group(1) or "asCopy: true" not in m.group(1):
            errors.append(f"{f.relative_to(root)}: document picker must be import-only (asCopy: true)")
    for token in forbidden:
        # Router.shared.openURL هو المتصفح الداخلي وليس فتحًا خارجيًا
        hits = [m.start() for m in re.finditer(re.escape(token), text)]
        for h in hits:
            before = text[max(0, h - 20):h]
            if token == "openURL(" and ("router." in before or "Router.shared." in before or "func " in before):
                continue
            errors.append(f"{f.relative_to(root)}: forbidden API {token}")
    for word in ["Haroun", "هارون", "Mohammed", "Mohammad"]:
        if word in text:
            errors.append(f"{f.relative_to(root)}: real name found")
    # ضمير المتكلم في النصوص العربية
    for lit in re.findall(r'"([^"\n]*[\u0600-\u06FF][^"\n]*)"', text):
        if re.search(r'(^|\s)(نحن|أنا|نقوم|لدينا|سنقوم)(\s|$|[،.])', lit):
            errors.append(f"{f.relative_to(root)}: first-person UI text: {lit}")

for other in [root / "ios" / "project.yml", root / "README.md"]:
    if other.exists():
        t = other.read_text(encoding="utf-8")
        for token in ["UIFileSharingEnabled", "LSSupportsOpeningDocumentsInPlace"]:
            if token in t:
                errors.append(f"{other.name}: {token} exposes files to the system")
        for word in ["Haroun", "هارون", "Mohammed"]:
            if word in t:
                errors.append(f"{other.name}: real name found")

sounds = ["alarm", "denied", "error", "expand", "folder", "granted", "info", "keyboard", "panels", "scan", "stdin", "stdout", "theme"]
for s in sounds:
    if not (src / "Resources" / "Sounds" / f"{s}.wav").exists():
        errors.append(f"missing sound {s}.wav")

# كل قيمة في SoundEffect لها ملف
enum = (src / "App" / "SoundFX.swift").read_text(encoding="utf-8")
m = re.search(r"case (alarm[^\n]+)", enum)
if m:
    for name in [x.strip() for x in m.group(1).split(",")]:
        if name not in sounds:
            errors.append(f"SoundEffect.{name} has no file")

if errors:
    print("\n".join(errors))
    sys.exit(1)
print(f"OK: {len(swift_files)} Swift files checked")
