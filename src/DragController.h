#pragma once

#include <QObject>
#include <QPointer>

class QTimer;

class DragController : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    explicit DragController(QObject *parent = nullptr);

    bool active() const;

    Q_INVOKABLE void beginDrag(QObject *folderData, int itemIndex,
                               bool fromOverflow);
    Q_INVOKABLE void cancelDrag(QObject *folderData = nullptr);

signals:
    void activeChanged();
    void dragFinished(QObject *folderData, int itemIndex, bool fromOverflow,
                      int globalX, int globalY);

private:
    void pollMouseButton();
    void clearSession();

    QTimer *m_pollTimer = nullptr;
    QPointer<QObject> m_folderData;
    int m_itemIndex = -1;
    bool m_fromOverflow = false;
};
