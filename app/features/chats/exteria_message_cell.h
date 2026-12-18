#import <UIKit/UIKit.h>

#import "exteria_avatar_cache.h"
#import "exteria_chat_item.h"
#import "exteria_bot_markup.h"
#import "exteria_media_cache.h"

@class ExteriaMessageCell;
@class ExteriaStickerLibrary;

@protocol ExteriaMessageCellDelegate <NSObject>
/* the address of a link in the text was tapped */
- (void)messageCell:(ExteriaMessageCell *)cell didTapLink:(NSString *)url;
@optional
/* a hold on a link of the text; NO lets the hold open the menu of the message instead */
- (BOOL)messageCell:(ExteriaMessageCell *)cell didHoldLink:(NSString *)url;
@required
/* the red mark of a message that did not go out was tapped */
- (void)messageCellDidLongPress:(ExteriaMessageCell *)cell;
- (void)messageCell:(ExteriaMessageCell *)cell didTapReaction:(ExteriaReaction *)reaction;
@optional
/* whether a hold on a reaction chip shows when it was put (a private chat); where it does not, a hold on the chip is a hold on the message as before */
- (BOOL)messageCellShowsReactionTime:(ExteriaMessageCell *)cell;
- (void)messageCell:(ExteriaMessageCell *)cell didHoldReaction:(ExteriaReaction *)reaction;
@required
- (void)messageCellDidTapFailed:(ExteriaMessageCell *)cell;
@optional
/* the part of the words the person selected in the bubble is to be quoted by an answer; offset counts UTF-16 units of the text */
- (void)messageCell:(ExteriaMessageCell *)cell didQuoteText:(NSString *)quote offset:(int32_t)offset;
@required
/* the preview of the message this one answers */
- (void)messageCellDidTapReply:(ExteriaMessageCell *)cell;
/* the card of a gift service message was tapped */
- (void)messageCellDidTapGift:(ExteriaMessageCell *)cell;
/* the play button or title of a song in a bubble was tapped */
- (void)messageCellDidTapAudio:(ExteriaMessageCell *)cell;
/* the file button of a document that has come was tapped: the file is at path, and name is what it was called */
- (void)messageCell:(ExteriaMessageCell *)cell didOpenFileAtPath:(NSString *)path name:(NSString *)name;
/* the comments row under a channel post, and the round button beside it */
- (void)messageCellDidTapComments:(ExteriaMessageCell *)cell;
- (void)messageCellDidTapShare:(ExteriaMessageCell *)cell;
/* the name or picture of the sender of a group message was tapped */
- (void)messageCellDidTapSender:(ExteriaMessageCell *)cell;
/* a service line (somebody joined, left, was added, renamed the chat) was tapped; the delegate opens the profile of who it is about */
@optional
- (void)messageCellDidTapDay:(ExteriaMessageCell *)cell;
- (void)messageCellDidTapService:(ExteriaMessageCell *)cell;
@required
@optional
- (void)messageCell:(ExteriaMessageCell *)cell answerSharingRequest:(BOOL)accept;
/* the card of a one-time photo, video, voice note or round video was tapped */
- (void)messageCellDidTapViewOnce:(ExteriaMessageCell *)cell;
/* the cross on the picture or file of a message that is still going up was tapped */
- (void)messageCellDidCancelSending:(ExteriaMessageCell *)cell;
/* the line "forwarded from" of a bubble was tapped */
- (void)messageCellDidTapForward:(ExteriaMessageCell *)cell;
@required
/* the photo, video or animation of a message was tapped */
- (void)messageCellDidTapMedia:(ExteriaMessageCell *)cell;
/* a tap on a message whose paid media is still locked */
- (void)messageCellDidTapPaid:(ExteriaMessageCell *)cell;
/* a button under a bot's message was pressed */
- (void)messageCell:(ExteriaMessageCell *)cell didPressButton:(ExteriaMarkupButton *)button;
/* a swipe to the left over the message answers it: asked before the swipe may start, and told when it went far enough */
- (BOOL)messageCellCanSwipeReply:(ExteriaMessageCell *)cell;
- (void)messageCellDidSwipeReply:(ExteriaMessageCell *)cell;
@optional
- (void)messageCell:(ExteriaMessageCell *)cell didTapCode:(ExteriaTextEntity *)entity;
/* a tap on a collapsed quote that is longer than its fold; quote is the offset where its entity starts, and the chat folds or opens it */
- (void)messageCell:(ExteriaMessageCell *)cell didToggleQuote:(NSUInteger)quote;
- (void)messageCellDidOpenArticle:(ExteriaMessageCell *)cell;
/* a tap on the summary of a details block of an article, by block index; the chat opens or closes it */
- (void)messageCell:(ExteriaMessageCell *)cell didToggleArticleDetails:(NSUInteger)block;
/* a tap on a picture, a video or a map of an article, by its media index in the article */
- (void)messageCell:(ExteriaMessageCell *)cell didTapArticleMedia:(NSUInteger)index;
/* a file, a song, a voice note or a video the person asked for has come whole; the chat keeps it in the list of downloads */
- (void)messageCell:(ExteriaMessageCell *)cell didDownloadMedia:(ExteriaMessage *)message;
- (void)messageCellDidRevealSpoiler:(ExteriaMessageCell *)cell;
/* a tap on a sticker that belongs to a pack: the screen shows the pack */
- (void)messageCellDidTapSticker:(ExteriaMessageCell *)cell;
/* a tap on the message that no link, picture, button or player of it took */
- (void)messageCellDidTapBody:(ExteriaMessageCell *)cell;
/* an answer of a poll was tapped, or the button under the answers when the index is -1 */
- (void)messageCell:(ExteriaMessageCell *)cell didTapPollAnswer:(NSInteger)index;
/* two taps on the message, when the setting for its direction gives them an action */
- (void)messageCellDidDoubleTap:(ExteriaMessageCell *)cell;
/* a tap on a row of a chat in which messages are being selected: the message goes in or out of the selection */
- (void)messageCellDidToggleSelection:(ExteriaMessageCell *)cell;
@end

/* one row of the chat */
@interface ExteriaMessageCell : UITableViewCell {
    id<ExteriaMessageCellDelegate> _delegate;
}

@property (nonatomic, assign) id<ExteriaMessageCellDelegate> delegate;
@property (nonatomic, readonly) ExteriaChatItem *item;
/* where the chip of a reaction stands in view's coordinates, CGRectZero when the row has no such chip */
- (CGRect)chipFrameOfReaction:(ExteriaReaction *)reaction inView:(UIView *)view;
/* the message whose picture the last tap hit: a picture of an album, or the message of the row; set before the delegate hears of the tap */
@property (nonatomic, readonly) ExteriaMessage *tappedMediaMessage;
/* an emoji, sticker or gif eligible for the visible animation budget, including files still loading */
@property (nonatomic, readonly) BOOL animatedSticker;
/* gives a single emoji its animation, nil leaves the emoji picture */
@property (nonatomic, retain) ExteriaStickerLibrary *stickerLibrary;

/* a moving list holds new sticker renderers and inline players until it settles */
@property (nonatomic, assign) BOOL activationDeferred;

/* the ring on the cross of a message that is going up follows the message's uploadProgress */
- (void)showUploadProgress;
/* a band of the accent color fades in over the row and out again: the message a reply, a search or a bookmark led to */
- (void)flashHighlight;
/* the card of a one-time file burns away; completion runs when the animation is over */
- (void)playBurnWithCompletion:(void (^)(void))completion;

/* readies the picture of a row that is not on screen yet; a row without a picture does nothing */
+ (void)prepareItem:(ExteriaChatItem *)item media:(ExteriaMediaCache *)media;

/* the item must already be laid out for the width of the table */
- (void)configureWithItem:(ExteriaChatItem *)item media:(ExteriaMediaCache *)media avatars:(ExteriaAvatarCache *)avatars;
/* a chat that is selecting shows a circle on every message that can be picked and takes every tap on it for a pick; the incoming ones step
   aside to make room for it. selected fills the circle */
- (void)setSelecting:(BOOL)selecting selected:(BOOL)selected animated:(BOOL)animated;
/* a picture of the row as it is drawn now, for the menu that keeps the message lit while the rest of the chat is dimmed */
- (UIImage *)contentSnapshot;
/* selects the word the last long press touched, with handles and a menu to copy or quote it */
- (void)beginTextSelection;
- (void)clearTextSelection;
- (BOOL)hasTextSelection;
/* a spinner on one button of the keyboard under the message while its press is answered; nil takes it away */
- (void)setBusyMarkupButton:(ExteriaMarkupButton *)button;
/* starts the round message of this cell if it is not already playing */
- (void)startRound;
/* the lottie sticker plays or rests on its first frame; any other cell ignores it */
- (void)setAnimating:(BOOL)animating;
- (void)refreshSpoilerMotion;
- (BOOL)replySwipeActive;
/* the height of the bubble as it is drawn now; the table reads it before a row is configured again and passes it to growBodyFromHeight: after, so a bubble that gains a
   reaction row grows instead of jumping */
- (CGFloat)bodyHeight;
- (void)growBodyFromHeight:(CGFloat)from;

@end
