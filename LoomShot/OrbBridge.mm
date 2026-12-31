#import "OrbBridge.h"

#import <opencv2/core.hpp>
#import <opencv2/features.hpp>
#import <opencv2/ORB.h>
#import <opencv2/BFMatcher.h>

#include <algorithm>
#include <cmath>
#include <vector>

@implementation LoomOrbShift

- (instancetype)initWithShift:(NSInteger)shift goodMatches:(NSInteger)good inliers:(NSInteger)inliers {
    self = [super init];
    if (self) {
        _shift = shift;
        _goodMatches = good;
        _inliers = inliers;
    }
    return self;
}

@end

LoomOrbShift *LoomOrbEstimateShift(NSData *previous, NSData *current, int width, int height) {
    if (width <= 0 || height <= 0) { return nil; }
    const NSUInteger need = (NSUInteger)width * (NSUInteger)height;
    if (previous.length < need || current.length < need) { return nil; }

    cv::Mat a(height, width, CV_8UC1, (void *)previous.bytes);
    cv::Mat b(height, width, CV_8UC1, (void *)current.bytes);

    cv::Ptr<cv::ORB> orb = cv::ORB::create(1500, 1.2f, 8, 15, 0, 2, cv::ORB::HARRIS_SCORE, 31, 15);
    std::vector<cv::KeyPoint> ka, kb;
    cv::Mat da, db;
    orb->detectAndCompute(a, cv::noArray(), ka, da);
    orb->detectAndCompute(b, cv::noArray(), kb, db);
    if (ka.empty() || kb.empty() || da.rows < 2 || db.rows < 2) { return nil; }

    cv::BFMatcher matcher(cv::NORM_HAMMING, false);
    std::vector<std::vector<cv::DMatch>> knn;
    matcher.knnMatch(da, db, knn, 2);

    std::vector<int> dys;
    dys.reserve(knn.size());
    for (const auto &mm : knn) {
        if (mm.size() < 2) { continue; }
        const cv::DMatch &m = mm[0];
        const float second = std::max(mm[1].distance, 1e-3f);
        if (m.distance / second > 0.78f) { continue; }   // 比例测试
        const cv::KeyPoint &kpA = ka[(size_t)m.queryIdx];
        const cv::KeyPoint &kpB = kb[(size_t)m.trainIdx];
        if (std::fabs(kpB.pt.x - kpA.pt.x) > 6.0) { continue; }  // 纯竖直滚动
        const int dy = (int)std::lround(kpB.pt.y - kpA.pt.y);
        if (dy <= 0) { continue; }
        dys.push_back(dy);
    }
    if (dys.size() < 8) { return nil; }

    // 直方图投票（±3 像素合并为同一簇），取最大簇
    std::sort(dys.begin(), dys.end());
    size_t bestCount = 0;
    int bestCenter = 0;
    size_t j = 0;
    for (size_t i = 0; i < dys.size(); i++) {
        if (j < i) { j = i; }
        while (j < dys.size() && dys[j] - dys[i] <= 3) { j++; }
        const size_t cnt = j - i;
        if (cnt > bestCount) {
            bestCount = cnt;
            bestCenter = dys[i] + (dys[j - 1] - dys[i]) / 2;
        }
    }
    if (bestCount < 10) { return nil; }
    if ((double)bestCount / (double)dys.size() < 0.30) { return nil; }

    std::vector<int> inliers;
    inliers.reserve(bestCount);
    for (int v : dys) {
        if (std::abs(v - bestCenter) <= 3) { inliers.push_back(v); }
    }
    if (inliers.empty()) { return nil; }
    std::sort(inliers.begin(), inliers.end());
    const int shift = inliers[inliers.size() / 2];

    return [[LoomOrbShift alloc] initWithShift:(NSInteger)shift
                                   goodMatches:(NSInteger)dys.size()
                                       inliers:(NSInteger)bestCount];
}
