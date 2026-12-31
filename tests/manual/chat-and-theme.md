# chat and theme interactions

## a download during an upload

1. Start downloading a document large enough to see several progress updates. Note the downloaded byte count.
2. Send a different document in the same chat while the first download is running. Scroll the first row off screen and back, then leave and reopen the chat.
3. Check that the first document still shows a cancel button and that its byte count never goes backwards. The outgoing document must show its own progress.
4. Cancel the upload. The download must finish and open the original document.
5. Repeat with fresh documents and cancel the download after scrolling back. The download arrow must return and the upload must finish.
6. Start another download, leave the chat until it finishes and return. The document should open without downloading again.

## multiple reactions

1. Use a non-premium account with a one-reaction limit and a fresh preferences domain where the one-time tip has not appeared.
2. In landscape on iPad, react to a message, then choose a different reaction on the same message.
3. Check that the tip is upright, centered over the chat interface and below the status bar. Rotate while it is visible and check its position again. Swipe up to dismiss it.

## app color

1. Open the app color editor in the Apple theme. Grab the hue thumb near its edge. Hold still, then drag slowly. Check that the thumb keeps the same offset from the finger.
2. Drag to the far right and release. Reopen the editor. The hue thumb must stay at the right endpoint even though both ends represent red.
3. Tap the track away from the thumb. Check that the thumb moves to the tap and that the theme applies once.
4. Repeat the drag with saturation and brightness. Interrupt a drag with a system gesture and check that the last committed color stays intact.
5. Repeat in the modern theme. Check that each theme keeps its own color.

## apple message bubbles on iOS 7

1. In the Apple theme open a chat with short replies, multiline messages and runs of incoming and outgoing messages.
2. Scroll in both directions, rotate and return to the chat. Check for intact rounded corners, mirrored tails and correct edges where consecutive messages meet.
3. Disable tails, repeat and open the chat preview in theme settings. Both views should render without a crash.

## reply above the message field

1. In the Apple theme, reply to a long message in a narrow chat. Check that the preview and field share one outline and the close button stays clear of the text.
2. Type several lines, rotate, then open the emoji panel. Check that the preview stays flush with the field and the last message remains visible at the bottom.
3. Enter selection mode and leave it. The preview should disappear with the field and return with the draft. Tap the close button and check that the draft text remains.
4. Repeat in the modern theme and edit a message. Check that the same panel grows and shrinks. In the classic theme check that the strip meets the system toolbar.
