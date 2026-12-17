#import "LoopEmojiIndex.h"

// Lower case and without accents, so that "Đường" and "duong" are the same word.
static NSString *Fold(NSString *text) {
    NSString *folded = [text stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch locale:nil];
    return [folded stringByReplacingOccurrencesOfString:@"đ" withString:@"d"];
}

@interface LoopEmojiEntry : NSObject
@property (nonatomic, copy) NSString *emoji;
@property (nonatomic, copy) NSString *vietnameseText;           // lower case with accents, for a tie-break
@property (nonatomic, copy) NSArray<NSString *> *vietnamese;    // the name and each keyword, folded and padded with a space on both sides
@property (nonatomic, copy) NSArray<NSString *> *english;
@end

@implementation LoopEmojiEntry
@end

static NSArray<NSString *> *Phrases(NSString *name, NSString *keywords) {
    NSMutableArray *phrases = [NSMutableArray array];
    NSMutableArray *all = [NSMutableArray arrayWithObject:name];
    if (keywords.length) [all addObjectsFromArray:[keywords componentsSeparatedByString:@"|"]];
    for (NSString *phrase in all) {
        if (phrase.length) [phrases addObject:[NSString stringWithFormat:@" %@ ", Fold(phrase)]];
    }
    return phrases;
}

static int Score(NSArray<NSString *> *phrases, NSString *whole, NSString *wordStart, NSString *query,
                 int exact, int word, int start, int inside) {
    int best = 0;
    for (NSString *phrase in phrases) {
        int score = 0;
        if ([phrase isEqualToString:whole]) score = exact;
        else if ([phrase containsString:whole]) score = word;
        else if ([phrase containsString:wordStart]) score = start;
        else if ([phrase containsString:query]) score = inside;
        if (score > best) best = score;
    }
    return best;
}

@implementation LoopEmojiIndex {
    NSArray<LoopEmojiEntry *> *_entries;
}

- (instancetype)initWithURL:(NSURL *)url {
    self = [super init];
    if (!self) return nil;
    NSString *text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil];
    NSMutableArray<LoopEmojiEntry *> *entries = [NSMutableArray array];
    for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
        NSArray<NSString *> *field = [line componentsSeparatedByString:@"\t"];
        if (field.count < 5 || !field[0].length) continue;
        LoopEmojiEntry *entry = [LoopEmojiEntry new];
        entry.emoji = field[0];
        entry.vietnameseText = [[NSString stringWithFormat:@"%@|%@", field[1], field[2]] lowercaseString];
        entry.vietnamese = Phrases(field[1], field[2]);
        entry.english = Phrases(field[3], field[4]);
        [entries addObject:entry];
    }
    _entries = entries;
    return self;
}

- (NSArray<NSString *> *)search:(NSString *)typed limit:(NSUInteger)limit {
    NSString *query = Fold(typed);
    if (!query.length) return @[];
    NSString *whole = [NSString stringWithFormat:@" %@ ", query];
    NSString *wordStart = [@" " stringByAppendingString:query];
    NSString *accented = typed.lowercaseString;
    BOOL hasAccents = ![accented isEqualToString:query];

    NSMutableData *scores = [NSMutableData dataWithLength:_entries.count * sizeof(int)];
    int *score = scores.mutableBytes;
    NSMutableArray<NSNumber *> *found = [NSMutableArray array];
    for (NSUInteger i = 0; i < _entries.count; i++) {
        LoopEmojiEntry *entry = _entries[i];
        int vietnamese = Score(entry.vietnamese, whole, wordStart, query, 100, 90, 70, 30);
        int english = Score(entry.english, whole, wordStart, query, 60, 55, 40, 10);
        int best = MAX(vietnamese, english);
        if (best == 0) continue;
        // Typing the accents on purpose ("cười") puts the exact word before the same word without accents.
        if (hasAccents && vietnamese >= 70 && [entry.vietnameseText containsString:accented]) best += 5;
        score[i] = best;
        [found addObject:@(i)];
    }
    [found sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
        int left = score[a.unsignedIntegerValue], right = score[b.unsignedIntegerValue];
        if (left != right) return left > right ? NSOrderedAscending : NSOrderedDescending;
        return [a compare:b];
    }];
    NSMutableArray<NSString *> *result = [NSMutableArray array];
    for (NSNumber *index in found) {
        if (result.count >= limit) break;
        [result addObject:_entries[index.unsignedIntegerValue].emoji];
    }
    return result;
}

@end
