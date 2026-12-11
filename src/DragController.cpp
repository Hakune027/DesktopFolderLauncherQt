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

QObject *DragController::folderData() const
{
    return m_folderData.data();
}

int DragController::itemIndex() const
{
    return m_itemIndex;
}

bool DragController::fromOverflow() const
{
    return m_fromOverflow;
}

int DragController::globalX() const
{
    return m_globalX;
}

int DragController::globalY() const
{
    return m_globalY;
}

void DragController::beginDrag(QObject *folderData, int itemIndex,
                               bool fromOverflow)
{
    if (!folderData || itemIndex < 0)
        return;

    m_folderData = folderData;
    m_itemIndex = itemIndex;
    m_fromOverflow = fromOverflow;
    const QPoint pos = QCursor::pos();
    m_globalX = pos.x();
    m_globalY = pos.y();
    m_pollTimer->start();
    emit positionChanged();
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
    const QPoint globalPosition = QCursor::pos();
    if (globalPosition.x() != m_globalX || globalPosition.y() != m_globalY) {
        m_globalX = globalPosition.x();
        m_globalY = globalPosition.y();
        emit positionChanged();
    }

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
