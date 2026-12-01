QT += core gui qml quick quickcontrols2 dbus

CONFIG += c++17 release
TARGET = prom
TEMPLATE = app

HEADERS += \
    src/backend.h \
    src/filemanager1.h \
    src/theme.h \
    src/translator.h

SOURCES += \
    src/main.cpp \
    src/backend.cpp \
    src/filemanager1.cpp \
    src/theme.cpp \
    src/translator.cpp

RESOURCES += src/resources.qrc
