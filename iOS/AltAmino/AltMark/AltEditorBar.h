#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

// The AltMark editor bar from ios-xp (AltEditorBar.x), for a text view's inputAccessoryView:
// undo/redo, inline styles, colours and effects, paragraph styles, blocks, templates, symbols,
// a formatting guide, find and replace. Edits go through the text view's input, so they undo.
UIView *AAEditorBarCreate(UITextView *textView);
// Puts text on its own line after the selection, as the bar's Insert menu does.
void AAEditorBarInsert(UIView *bar, NSString *text);
// Updates the undo/redo buttons after typing.
void AAEditorBarRefresh(UIView *bar);

NS_ASSUME_NONNULL_END
