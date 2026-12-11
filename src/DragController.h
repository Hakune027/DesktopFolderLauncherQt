#pragma once

#include <QObject>
#include <QPointer>

class QTimer;

class DragController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)
    Q_PROPERTY(QObject *folderData READ folderData NOTIFY activeChanged)
    Q_PROPERTY(int itemIndex READ itemIndex NOTIFY activeChanged)
    Q_PROPERTY(bool fromOverflow READ fromOverflow NOTIFY activeChanged)
    Q_PROPERTY(int globalX READ globalX NOTIFY positionChanged)
    Q_PROPERTY(int globalY READ globalY NOTIFY positionChanged)

public:
    explicit DragController(QObject *parent = nullptr);

    bool active() const;
    QObject *folderData() const;
    int itemIndex() const;
    bool fromOverflow() const;
    int globalX() const;
    int globalY() const;

    Q_INVOKABLE void beginDrag(QObject *folderData, int itemIndex,
                               bool fromOverflow);
    Q_INVOKABLE void cancelDrag(QObject *folderData = nullptr);

signals:
    void activeChanged();
    void positionChanged();
    void dragFinished(QObject *folderData, int itemIndex, bool fromOverflow,
                      int globalX, int globalY);

private:
    void pollMouseButton();
    void clearSession();

    QTimer *m_pollTimer = nullptr;
    QPointer<QObject> m_folderData;
    int m_itemIndex = -1;
    bool m_fromOverflow = false;
    int m_globalX = 0;
    int m_globalY = 0;
};
