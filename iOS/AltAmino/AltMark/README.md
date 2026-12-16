# AltMark

AltMarkApply.m is the part of ios-xp's AltMarkRender.x before its hooks (AAMarkApply).
AltMark.{h,m}, AltMarkDraw.{h,m} and AltBlocks.{h,m} are copied unchanged from altamino/ios-xp
(src/features, commit 78ef81e), where they were tested on device. They are plain UIKit/CoreText and
don't depend on the Amino app; ios-xp's hook files (*.x) are not needed here because this app owns
its text views. Swift reaches them through AltAmino-Bridging-Header.h; MarkText.swift is the entry point.

When AltMark changes in ios-xp, copy the files again rather than editing them here.

AltEditorBar.m is ios-xp's src/features/AltEditorBar.x (same commit) with three changes: the
Logos hooks that attached it to Amino's compose views are replaced by AAEditorBarCreate /
AAEditorBarInsert / AAEditorBarRefresh (AltEditorBar.h), AAT() always returns English, and
AALocalizedString is a two-key shim for Cancel and OK.
