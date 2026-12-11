#include "WindowEffects.h"

#include <QTimer>
#include <QVariantAnimation>
#include <QtGlobal>
#include <utility>

#ifdef Q_OS_WIN
#include <windows.h>
#include <dwmapi.h>

namespace {
enum AccentState {
    AccentDisabled = 0,
    AccentEnableTransparentGradient = 2,
    AccentEnableBlurBehind = 3,
    AccentEnableAcrylicBlurBehind = 4
};

struct AccentPolicy {
    int state;
    int flags;
    DWORD gradientColor;
    int animationId;
};

struct WindowCompositionAttributeData {
    int attribute;
    void *data;
    SIZE_T sizeOfData;
};

using SetWindowCompositionAttributeFunction = BOOL(WINAPI *)(HWND, WindowCompositionAttributeData *);
constexpr int WindowCompositionAttributeAccentPolicy = 19;
constexpr DWORD DwmWindowCornerPreference = 33;
constexpr DWORD DwmUseImmersiveDarkMode = 20;
constexpr DWORD DwmBorderColor = 34;
constexpr DWORD DwmCaptionColor = 35;
constexpr DWORD DwmTextColor = 36;
constexpr DWORD DwmSystemBackdropType = 38;
constexpr DWORD DwmWindowCornerDefault = 0;
constexpr DWORD DwmWindowCornerDoNotRound = 1;
constexpr DWORD DwmWindowCornerRound = 2;
constexpr DWORD DwmSystemBackdropNone = 1;
constexpr DWORD DwmSystemBackdropMainWindow = 2;
constexpr DWORD DwmSystemBackdropTransientWindow = 3;
constexpr DWORD DwmSystemBackdropTabbedWindow = 4;

SetWindowCompositionAttributeFunction setWindowCompositionAttribute()
{
    static const auto function = reinterpret_cast<SetWindowCompositionAttributeFunction>(
        GetProcAddress(GetModuleHandleW(L"user32.dll"),
                       "SetWindowCompositionAttribute"));
    return function;
}
}
#endif

WindowEffects::WindowEffects(QObject *parent)
    : QObject(parent)
{
#ifdef Q_OS_WIN
    m_desktopClickTimer = new QTimer(this);
    // Desktop folders only need click-dismissal responsiveness, not frame-rate
    // polling. A 50 ms interval reduces permanent CPU wakeups substantially.
    m_desktopClickTimer->setInterval(50);
    connect(m_desktopClickTimer, &QTimer::timeout, this, [this] {
        const bool down = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
        if (down && !m_leftButtonDown) {
            POINT point{};
            GetCursorPos(&point);
            HWND hwnd = WindowFromPoint(point);
            bool desktopSurface = false;
            while (hwnd) {
                wchar_t className[128]{};
                GetClassNameW(hwnd, className, 128);
                desktopSurface = wcscmp(className, L"Progman") == 0
                        || wcscmp(className, L"WorkerW") == 0
                        || wcscmp(className, L"SHELLDLL_DefView") == 0
                        || wcscmp(className, L"SysListView32") == 0;
                if (desktopSurface)
                    break;
                hwnd = GetParent(hwnd);
            }
            if (desktopSurface)
                emit desktopClicked();
        }
        m_leftButtonDown = down;
    });
    m_desktopClickTimer->start();
#endif
}

void WindowEffects::animateGeometry(QWindow *window, int x, int y,
                                    int width, int height, int duration)
{
    if (!window)
        return;

    if (auto oldAnimation = m_geometryAnimations.value(window)) {
        oldAnimation->stop();
        oldAnimation->deleteLater();
    }

    auto *animation = new QVariantAnimation(this);
    m_geometryAnimations.insert(window, animation);
    animation->setStartValue(window->geometry());
    animation->setEndValue(QRect(x, y, qMax(1, width), qMax(1, height)));
    animation->setDuration(qMax(0, duration));
    animation->setEasingCurve(QEasingCurve::OutCubic);
    const QPointer<QWindow> guardedWindow(window);
    connect(animation, &QVariantAnimation::valueChanged, this,
            [this, guardedWindow](const QVariant &value) {
        if (!guardedWindow)
            return;
        const QRect rect = value.toRect();
        // QRect/QWindow coordinates are device-independent. Passing these
        // values directly to SetWindowPos treats them as physical pixels and
        // sends windows to the wrong position on scaled or mixed-DPI screens.
        // QWindow performs the native conversion while still applying the
        // complete geometry as one operation.
        guardedWindow->setGeometry(rect);
        const auto clipIt = m_clipStates.constFind(guardedWindow.data());
        if (clipIt != m_clipStates.cend() && clipIt->cornerRadius >= 0)
            updateWindowClip(guardedWindow.data(), clipIt->cornerRadius);
    });
    connect(animation, &QVariantAnimation::finished, this,
            [this, window, animation] {
        if (m_geometryAnimations.value(window) == animation)
            m_geometryAnimations.remove(window);
        animation->deleteLater();
    });
    connect(window, &QObject::destroyed, animation, [this, window] {
        m_geometryAnimations.remove(window);
        m_clipStates.remove(window);
        m_glassStates.remove(window);
    });
    animation->start();
}

void WindowEffects::sendToDesktopLayer(QWindow *window)
{
    if (!window)
        return;
    bool registered = false;
    for (const QPointer<QWindow> &candidate : std::as_const(m_desktopWindows)) {
        if (candidate == window) {
            registered = true;
            break;
        }
    }
    if (!registered) {
        m_desktopWindows.append(window);
        connect(window, &QObject::destroyed, this, [this, window] {
            for (qsizetype i = m_desktopWindows.size() - 1; i >= 0; --i) {
                if (!m_desktopWindows.at(i) || m_desktopWindows.at(i) == window)
                    m_desktopWindows.removeAt(i);
            }
        });
    }
#ifdef Q_OS_WIN
    SetWindowPos(reinterpret_cast<HWND>(window->winId()), HWND_BOTTOM,
                 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
#else
    window->lower();
#endif
}

void WindowEffects::raiseInDesktopLayer(QWindow *window)
{
    if (!window)
        return;

    // Register the target and put the whole managed group behind ordinary
    // applications. Moving the target to HWND_BOTTOM first and every sibling
    // afterwards leaves the target highest inside this bottom-level group.
    sendToDesktopLayer(window);
#ifdef Q_OS_WIN
    SetWindowPos(reinterpret_cast<HWND>(window->winId()), HWND_BOTTOM,
                 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
    for (const QPointer<QWindow> &candidate : std::as_const(m_desktopWindows)) {
        if (!candidate || candidate == window)
            continue;
        SetWindowPos(reinterpret_cast<HWND>(candidate->winId()), HWND_BOTTOM,
                     0, 0, 0, 0,
                     SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE | SWP_NOOWNERZORDER);
    }
#else
    window->raise();
#endif
}

void WindowEffects::updateWindowClip(QWindow *window, int cornerRadius)
{
#ifdef Q_OS_WIN
    if (!window)
        return;
    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    if (cornerRadius < 0) {
        const auto it = m_clipStates.constFind(window);
        if (it == m_clipStates.cend())
            return;
        const bool hadRegion = it->physRadius > 0;
        m_clipStates.remove(window);
        if (hadRegion)
            SetWindowRgn(hwnd, nullptr, FALSE);
        return;
    }

    const qreal dpr = window->devicePixelRatio();
    const int width = qMax(1, qRound(window->width() * dpr));
    const int height = qMax(1, qRound(window->height() * dpr));
    const int radius = qBound(0, qRound(cornerRadius * dpr), qMin(width, height) / 2);

    const auto it = m_clipStates.constFind(window);
    if (it != m_clipStates.cend()
            && it->cornerRadius == cornerRadius
            && it->physWidth == width
            && it->physHeight == height
            && it->physRadius == radius) {
        return;
    }

    if (it == m_clipStates.cend()) {
        connect(window, &QObject::destroyed, this, [this, window] {
            m_clipStates.remove(window);
            m_glassStates.remove(window);
        });
    }
    const bool hadRegion = it != m_clipStates.cend() && it->physRadius > 0;
    m_clipStates.insert(window, ClipState{cornerRadius, width, height, radius});

    if (radius == 0) {
        if (hadRegion)
            SetWindowRgn(hwnd, nullptr, FALSE);
        return;
    }

    // CreateRoundRectRgn uses exclusive right/bottom coordinates; +1 preserves
    // the full client rect while clipping the native blur backdrop cleanly.
    HRGN region = CreateRoundRectRgn(0, 0, width + 1, height + 1,
                                     radius * 2, radius * 2);
    if (region && !SetWindowRgn(hwnd, region, FALSE))
        DeleteObject(region);
#else
    Q_UNUSED(window);
    Q_UNUSED(cornerRadius);
#endif
}

bool WindowEffects::applyFrostedGlass(QWindow *window, bool enabled,
                                      bool lightTheme, bool windowShadow,
                                      int cornerRadius)
{
#ifdef Q_OS_WIN
    if (!window)
        return false;

    const auto prevIt = m_glassStates.constFind(window);
    if (prevIt != m_glassStates.cend()
            && prevIt->enabled == enabled
            && prevIt->lightTheme == lightTheme
            && prevIt->windowShadow == windowShadow) {
        if (!windowShadow)
            updateWindowClip(window, enabled ? qMax(0, cornerRadius) : -1);
        return true;
    }

    if (!enabled && prevIt == m_glassStates.cend() && !windowShadow)
        return true;

    HWND hwnd = reinterpret_cast<HWND>(window->winId());
    const auto setCompositionAttribute = setWindowCompositionAttribute();
    if (!setCompositionAttribute)
        return false;

    if (prevIt == m_glassStates.cend()) {
        connect(window, &QObject::destroyed, this, [this, window] {
            m_glassStates.remove(window);
            m_clipStates.remove(window);
        });
    }
    m_glassStates.insert(window, GlassState{enabled, lightTheme, windowShadow});

    AccentPolicy policy = {};
    DWORD backdropType = DwmSystemBackdropNone;
    policy.state = enabled ? AccentEnableBlurBehind : AccentDisabled;
    policy.flags = 0;
    // GradientColor is ABGR. Theme tint is rendered by QML and controlled by
    // background opacity. Keep the native layer almost colorless so blur
    // strength stays separate.
    const int tintAlpha = enabled ? 1 : 0;
    const DWORD tintColor = lightTheme ? 0x00FFFFFF : 0x00000000;
    policy.gradientColor = (static_cast<DWORD>(tintAlpha) << 24) | tintColor;

    WindowCompositionAttributeData data = {};
    data.attribute = WindowCompositionAttributeAccentPolicy;
    data.data = &policy;
    data.sizeOfData = sizeof(policy);
    const bool applied = setCompositionAttribute(hwnd, &data);

    DwmSetWindowAttribute(hwnd, DwmSystemBackdropType,
                          &backdropType, sizeof(backdropType));

    if (!windowShadow) {
        // Frameless desktop cards must not request DWM rounded corners or
        // frame extension: on Windows 11, DWMWCP_ROUND forces a native drop
        // shadow and fixed ~8px rounding that conflicts with custom radii.
        const MARGINS zeroMargins = {0, 0, 0, 0};
        DwmExtendFrameIntoClientArea(hwnd, &zeroMargins);
        const DWORD cornerPreference = DwmWindowCornerDoNotRound;
        DwmSetWindowAttribute(hwnd, DwmWindowCornerPreference,
                              &cornerPreference, sizeof(cornerPreference));
        updateWindowClip(window, enabled ? qMax(0, cornerRadius) : -1);
        return applied;
    }

    updateWindowClip(window, -1);

    MARGINS margins = enabled ? MARGINS{-1, -1, -1, -1} : MARGINS{0, 0, 0, 0};
    DwmExtendFrameIntoClientArea(hwnd, &margins);

    // Keep the native caption visually continuous with the QML surface while
    // retaining Windows 11 snap layouts, system buttons and rounded corners.
    const BOOL darkCaption = lightTheme ? FALSE : TRUE;
    DwmSetWindowAttribute(hwnd, DwmUseImmersiveDarkMode,
                          &darkCaption, sizeof(darkCaption));
    constexpr COLORREF defaultCaptionColor = 0xFFFFFFFF;
    const COLORREF captionColor = enabled
            ? defaultCaptionColor
            : (lightTheme ? RGB(245, 245, 245) : RGB(23, 24, 29));
    const COLORREF textColor = lightTheme ? RGB(24, 24, 24) : RGB(245, 245, 245);
    constexpr COLORREF noBorderColor = 0xFFFFFFFE;
    const COLORREF borderColor = enabled ? noBorderColor : captionColor;
    DwmSetWindowAttribute(hwnd, DwmCaptionColor,
                          &captionColor, sizeof(captionColor));
    DwmSetWindowAttribute(hwnd, DwmTextColor,
                          &textColor, sizeof(textColor));
    DwmSetWindowAttribute(hwnd, DwmBorderColor,
                          &borderColor, sizeof(borderColor));

    const DWORD cornerPreference = enabled ? DwmWindowCornerRound : DwmWindowCornerDefault;
    DwmSetWindowAttribute(hwnd, DwmWindowCornerPreference,
                          &cornerPreference, sizeof(cornerPreference));
    return applied;
#else
    Q_UNUSED(window);
    Q_UNUSED(enabled);
    Q_UNUSED(lightTheme);
    Q_UNUSED(windowShadow);
    Q_UNUSED(cornerRadius);
    return false;
#endif
}
