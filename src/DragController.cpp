#include "DragController.h"

#include <QGuiApplication>
#include <QCursor>
#include <QTimer>

#ifdef Q_OS_WIN
#include <windows.h>
#endif

DragController::DragController(QObject *parent)
    : QObject(parent),
      m_pollTimer(new QTimer(this))
{
    m_pollTimer->setInterval(8);
    connect(m_pollTimer, &QTimer::timeout,
            this, &DragController::pollMouseButton);
}

bool DragController::active() const
{
    return !m_folderData.isNull();
}

void DragController::beginDrag(QObject *folderData, int itemIndex,
                               bool fromOverflow)
{
    if (!folderData || itemIndex < 0)
        return;

    const bool wasActive = active();
    m_folderData = folderData;
    m_itemIndex = itemIndex;
    m_fromOverflow = fromOverflow;
    m_pollTimer->start();
    if (!wasActive)
        emit activeChanged();
}

void DragController::cancelDrag(QObject *folderData)
{
    if (!active() || (folderData && folderData != m_folderData))
        return;
    clearSession();
}

void DragController::pollMouseButton()
{
#ifdef Q_OS_WIN
    const bool leftButtonDown = (GetAsyncKeyState(VK_LBUTTON) & 0x8000) != 0;
#else
    const bool leftButtonDown = QGuiApplication::mouseButtons().testFlag(Qt::LeftButton);
#endif
    if (leftButtonDown)
        return;

    QObject *folderData = m_folderData.data();
    const int itemIndex = m_itemIndex;
    const bool fromOverflow = m_fromOverflow;
    const QPoint globalPosition = QCursor::pos();
    clearSession();
    if (folderData)
        emit dragFinished(folderData, itemIndex, fromOverflow,
                          globalPosition.x(), globalPosition.y());
}

void DragController::clearSession()
{
    const bool wasActive = active();
    m_pollTimer->stop();
    m_folderData.clear();
    m_itemIndex = -1;
    m_fromOverflow = false;
    if (wasActive)
        emit activeChanged();
}
