#pragma once

#include <QObject>
#include <QHash>
#include <QPointer>
#include <QWindow>

class QVariantAnimation;
class QTimer;

class WindowEffects : public QObject
{
    Q_OBJECT
public:
    explicit WindowEffects(QObject *parent = nullptr);

    Q_INVOKABLE bool applyFrostedGlass(QWindow *window, bool enabled,
                                       bool lightTheme, bool windowShadow = true,
                                       int cornerRadius = -1);
    Q_INVOKABLE void updateWindowClip(QWindow *window, int cornerRadius);
    Q_INVOKABLE void animateGeometry(QWindow *window, int x, int y,
                                     int width, int height, int duration = 240);
    Q_INVOKABLE void sendToDesktopLayer(QWindow *window);
    Q_INVOKABLE void raiseInDesktopLayer(QWindow *window);

signals:
    void desktopClicked();

private:
    struct ClipState {
        int cornerRadius = -1;
        int physWidth = 0;
        int physHeight = 0;
        int physRadius = -1;
    };
    struct GlassState {
        bool enabled = false;
        bool lightTheme = false;
        bool windowShadow = true;
    };

    QHash<QWindow *, QPointer<QVariantAnimation>> m_geometryAnimations;
    QHash<QWindow *, ClipState> m_clipStates;
    QHash<QWindow *, GlassState> m_glassStates;
    QList<QPointer<QWindow>> m_desktopWindows;
    QTimer *m_desktopClickTimer = nullptr;
    bool m_leftButtonDown = false;
};
