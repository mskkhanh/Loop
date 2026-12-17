#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// The list of common emoji behind the ":" picker (Resources/Emoji.tsv) and the search over it.
// Typing works with or without Vietnamese accents: "cuoi" finds "cười".
@interface LoopEmojiIndex : NSObject
- (instancetype)initWithURL:(NSURL *)url;
// The emoji that match, best first. A whole keyword beats a word of a name, which beats the start of a word, which beats a
// match inside a word. Vietnamese beats English. Equal matches keep the order of the file: the most used emoji first.
- (NSArray<NSString *> *)search:(NSString *)query limit:(NSUInteger)limit;
@end

NS_ASSUME_NONNULL_END
