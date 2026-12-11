//
//  NYTPhotosOverlayView.m
//  NYTPhotoViewer
//
//  Created by Brian Capps on 2/17/15.
//
//

#import "NYTPhotosOverlayView.h"
#import "NYTPhotoCaptionViewLayoutWidthHinting.h"

@interface UIView (NYTSafeArea)

@property (nonatomic, readonly, strong) UILayoutGuide *safeAreaLayoutGuide;

@end

/// 取当前 view 真正所在 window 的安全区。iPhone Duo 上右侧竖排系统区（约 84pt）
/// 不会体现在全屏 present 的 view.safeAreaInsets 上，导航栏必须以 window 为准。
/// 优先用 self.window（presented view 所属 window），再用逐边最大值合并 view 自身
/// 安全区，避免某些姿态下 window 上报不全导致按钮压进系统区。
static UIEdgeInsets NYTEffectiveSafeAreaInsets(UIView *view) {
    UIEdgeInsets insets = UIEdgeInsetsZero;
    if (@available(iOS 11.0, *)) {
        UIEdgeInsets viewInsets = view.safeAreaInsets;
        UIWindow *window = view.window;
        UIEdgeInsets windowInsets = window ? window.safeAreaInsets : UIEdgeInsetsZero;
        insets = UIEdgeInsetsMake(MAX(viewInsets.top, windowInsets.top),
                                  MAX(viewInsets.left, windowInsets.left),
                                  MAX(viewInsets.bottom, windowInsets.bottom),
                                  MAX(viewInsets.right, windowInsets.right));
    }
    return insets;
}

@interface NYTPhotosOverlayView ()

@property (nonatomic) UINavigationItem *navigationItem;
@property (nonatomic) UINavigationBar *navigationBar;

/// 导航栏相对 self 边缘的约束，常量按真实安全区动态更新（兼容 Duo 展开/折叠/旋转）
@property (nonatomic) NSLayoutConstraint *navigationBarTopConstraint;
@property (nonatomic) NSLayoutConstraint *navigationBarLeftConstraint;
@property (nonatomic) NSLayoutConstraint *navigationBarRightConstraint;
@property (nonatomic) UIEdgeInsets lastAppliedSafeAreaInsets;

@end

@implementation NYTPhotosOverlayView

#pragma mark - UIView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    
    if (self) {
        [self setupNavigationBar];
    }
    
    return self;
}

// Pass the touches down to other views: http://stackoverflow.com/a/8104378
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];
    
    if (hitView == self) {
        return nil;
    }
    
    return hitView;
}

- (void)layoutSubviews {
    // iPhone Duo 折叠/展开或旋转时安全区会变化，按真实安全区刷新导航栏位置
    [self nyt_updateNavigationBarSafeAreaConstraints];

    // The navigation bar has a different intrinsic content size upon rotation, so we must update to that new size.
    // Do it without animation to more closely match the behavior in `UINavigationController`
    [UIView performWithoutAnimation:^{
        [self.navigationBar invalidateIntrinsicContentSize];
        [self.navigationBar layoutIfNeeded];
    }];
    
    [super layoutSubviews];

    if ([self.captionView conformsToProtocol:@protocol(NYTPhotoCaptionViewLayoutWidthHinting)]) {
        [(id<NYTPhotoCaptionViewLayoutWidthHinting>) self.captionView setPreferredMaxLayoutWidth:self.bounds.size.width];
    }
}

#pragma mark - NYTPhotosOverlayView

- (void)setupNavigationBar {
    self.navigationBar = [[UINavigationBar alloc] init];
    self.navigationBar.translatesAutoresizingMaskIntoConstraints = NO;
    
    // Make navigation bar background fully transparent.
    self.navigationBar.backgroundColor = [UIColor clearColor];
    self.navigationBar.barTintColor = nil;
    self.navigationBar.translucent = YES;
    self.navigationBar.shadowImage = [[UIImage alloc] init];
    [self.navigationBar setBackgroundImage:[[UIImage alloc] init] forBarMetrics:UIBarMetricsDefault];
    
    self.navigationItem = [[UINavigationItem alloc] initWithTitle:@""];
    self.navigationBar.items = @[self.navigationItem];
    
    [self addSubview:self.navigationBar];
    
    // 约束到 self 边缘，再按真实安全区设置常量。iPhone Duo 上关闭/分享按钮会
    // 落在安全区内，避开右侧竖排系统区域；普通设备 inset 为 0 时行为不变。
    self.navigationBarTopConstraint = [self.navigationBar.topAnchor constraintEqualToAnchor:self.topAnchor];
    self.navigationBarLeftConstraint = [self.navigationBar.leftAnchor constraintEqualToAnchor:self.leftAnchor];
    self.navigationBarRightConstraint = [self.navigationBar.rightAnchor constraintEqualToAnchor:self.rightAnchor];
    [self addConstraints:@[self.navigationBarTopConstraint, self.navigationBarLeftConstraint, self.navigationBarRightConstraint]];
    [self nyt_updateNavigationBarSafeAreaConstraints];
}

/// 按当前真实安全区更新导航栏的 top/left/right 间距。
/// iPhone Duo 全屏 present 的 view 安全区可能不含右侧竖排系统区（约 84pt），
/// 用 view 与 window 安全区逐边取最大值，才能让导航栏（及其按钮）完整落在安全区。
- (void)nyt_updateNavigationBarSafeAreaConstraints {
    UIEdgeInsets insets = NYTEffectiveSafeAreaInsets(self);
    if (UIEdgeInsetsEqualToEdgeInsets(insets, self.lastAppliedSafeAreaInsets)) {
        return;
    }
    self.lastAppliedSafeAreaInsets = insets;
    self.navigationBarTopConstraint.constant = insets.top;
    self.navigationBarLeftConstraint.constant = insets.left;
    self.navigationBarRightConstraint.constant = -insets.right;
}

- (void)setCaptionView:(UIView *)captionView {
    if (self.captionView == captionView) {
        return;
    }
    
    [self.captionView removeFromSuperview];
    
    _captionView = captionView;
    
    self.captionView.translatesAutoresizingMaskIntoConstraints = NO;
    [self addSubview:self.captionView];

    if ([self respondsToSelector:@selector(safeAreaLayoutGuide)] && self.captionViewRespectsSafeArea) {
        NSLayoutConstraint *bottomConstraint = [self.captionView.bottomAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.bottomAnchor];
        NSLayoutConstraint *leftConstraint = [self.captionView.leftAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.leftAnchor];
        NSLayoutConstraint *rightConstraint = [self.captionView.rightAnchor constraintEqualToAnchor:self.safeAreaLayoutGuide.rightAnchor];
        [self addConstraints:@[bottomConstraint, leftConstraint, rightConstraint]];
    } else {
        NSLayoutConstraint *bottomConstraint = [NSLayoutConstraint constraintWithItem:self.captionView attribute:NSLayoutAttributeBottom relatedBy:NSLayoutRelationEqual toItem:self attribute:NSLayoutAttributeBottom multiplier:1.0 constant:0.0];
        NSLayoutConstraint *widthConstraint = [NSLayoutConstraint constraintWithItem:self.captionView attribute:NSLayoutAttributeWidth relatedBy:NSLayoutRelationEqual toItem:self attribute:NSLayoutAttributeWidth multiplier:1.0 constant:0.0];
        NSLayoutConstraint *horizontalPositionConstraint = [NSLayoutConstraint constraintWithItem:self.captionView attribute:NSLayoutAttributeCenterX relatedBy:NSLayoutRelationEqual toItem:self attribute:NSLayoutAttributeCenterX multiplier:1.0 constant:0.0];
        [self addConstraints:@[bottomConstraint, widthConstraint, horizontalPositionConstraint]];
    }
}

- (UIBarButtonItem *)leftBarButtonItem {
    return self.navigationItem.leftBarButtonItem;
}

- (void)setLeftBarButtonItem:(UIBarButtonItem *)leftBarButtonItem {
    [self.navigationItem setLeftBarButtonItem:leftBarButtonItem animated:NO];
}

- (NSArray *)leftBarButtonItems {
    return self.navigationItem.leftBarButtonItems;
}

- (void)setLeftBarButtonItems:(NSArray *)leftBarButtonItems {
    [self.navigationItem setLeftBarButtonItems:leftBarButtonItems animated:NO];
}

- (UIBarButtonItem *)rightBarButtonItem {
    return self.navigationItem.rightBarButtonItem;
}

- (void)setRightBarButtonItem:(UIBarButtonItem *)rightBarButtonItem {
    [self.navigationItem setRightBarButtonItem:rightBarButtonItem animated:NO];
}

- (NSArray *)rightBarButtonItems {
    return self.navigationItem.rightBarButtonItems;
}

- (void)setRightBarButtonItems:(NSArray *)rightBarButtonItems {
    [self.navigationItem setRightBarButtonItems:rightBarButtonItems animated:NO];
}

- (NSString *)title {
    return self.navigationItem.title;
}

- (void)setTitle:(NSString *)title {
    self.navigationItem.title = title;
}

- (NSDictionary *)titleTextAttributes {
    return self.navigationBar.titleTextAttributes;
}

- (void)setTitleTextAttributes:(NSDictionary *)titleTextAttributes {
    self.navigationBar.titleTextAttributes = titleTextAttributes;
}

@end
