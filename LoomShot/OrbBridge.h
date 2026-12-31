#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// ORB 特征匹配的结果：两幅同尺寸灰度图之间的竖直滚动位移。
@interface LoomOrbShift : NSObject
/// 灰度图坐标下的位移（正数 = 内容向上滚动，下一张露出了更靠下的内容）。
@property (nonatomic, readonly) NSInteger shift;
/// 通过比例测试的匹配数。
@property (nonatomic, readonly) NSInteger goodMatches;
/// 与主位移一致的匹配数。
@property (nonatomic, readonly) NSInteger inliers;
- (instancetype)initWithShift:(NSInteger)shift
                  goodMatches:(NSInteger)good
                      inliers:(NSInteger)inliers;
@end

/// 用 ORB + BFMatcher(Hamming) 估计 previous → current 的竖直位移。
/// 两幅图必须同尺寸、单通道 8 位灰度（data 长度为 width*height）。
/// 匹配不可靠（特征太少、不能达成一致）时返回 nil。
FOUNDATION_EXPORT LoomOrbShift * _Nullable LoomOrbEstimateShift(NSData *previous, NSData *current,
                                                                 int width, int height);

NS_ASSUME_NONNULL_END
