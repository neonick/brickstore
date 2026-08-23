// Copyright (C) 2026 BrickFox
// SPDX-License-Identifier: GPL-3.0-only
//
// Desktop-only: отправляет открытый документ в preview BrickFox.
// Apply остаётся явным действием в браузере. Требует BrickStore >= 2024.1
// (ExtensionScriptAction.actionFunction, Document.lots, XMLHttpRequest).

import BrickStore 1.1
import BrickLink 1.1
import QtQuick
import QtQuick.Window

Script {
    name: "brickfox-send"
    author: "BrickFox"
    version: "0.1"

    readonly property string ingestUrl: "https://brickfox.ru/seller-import-brickstore"

    ExtensionScriptAction {
        text: qsTr("Отправить склад в BrickFox…")
        location: ExtensionScriptAction.ExtrasMenu
        actionFunction: () => sendToBrickFox()
    }

    function xmlEscape(value) {
        return String(value === undefined || value === null ? "" : value)
            .replace(/&/g, "&amp;")
            .replace(/</g, "&lt;")
            .replace(/>/g, "&gt;")
            .replace(/"/g, "&quot;")
            .replace(/'/g, "&apos;")
    }

    function tag(name, value) {
        if (value === undefined || value === null || value === "")
            return ""
        return "<" + name + ">" + xmlEscape(value) + "</" + name + ">"
    }

    function statusCode(lot) {
        if (lot.status === BrickLink.Status.Exclude)
            return "X"
        if (lot.status === BrickLink.Status.Extra)
            return "E"
        return "I"
    }

    function conditionCode(lot) {
        return lot.condition === BrickLink.Condition.New ? "N" : "U"
    }

    function subConditionCode(lot) {
        if (lot.subCondition === BrickLink.SubCondition.Complete)
            return "C"
        if (lot.subCondition === BrickLink.SubCondition.Incomplete)
            return "I"
        if (lot.subCondition === BrickLink.SubCondition.Sealed)
            return "M"
        return ""
    }

    function itemTypeId(lot) {
        if (lot.itemType && !lot.itemType.isNull)
            return lot.itemType.id
        return ""
    }

    function colorId(lot) {
        if (lot.color && !lot.color.isNull)
            return lot.color.id
        return 0
    }

    function lotToItem(lot) {
        let parts = [
            tag("ItemID", lot.itemId),
            tag("ItemTypeID", itemTypeId(lot)),
            tag("ColorID", colorId(lot)),
            tag("Qty", lot.quantity),
            tag("Price", Number(lot.price).toFixed(3)),
            tag("Condition", conditionCode(lot)),
            tag("Status", statusCode(lot)),
            tag("Sale", lot.sale),
            tag("Bulk", lot.bulkQuantity),
            tag("Comments", lot.comments),
            tag("Remarks", lot.remarks),
            tag("LotID", lot.lotId ? lot.lotId : ""),
            tag("SubCondition", subConditionCode(lot)),
            tag("TQ1", lot.tier1Quantity ? lot.tier1Quantity : ""),
            tag("TP1", lot.tier1Quantity ? Number(lot.tier1Price).toFixed(3) : ""),
            tag("TQ2", lot.tier2Quantity ? lot.tier2Quantity : ""),
            tag("TP2", lot.tier2Quantity ? Number(lot.tier2Price).toFixed(3) : ""),
            tag("TQ3", lot.tier3Quantity ? lot.tier3Quantity : ""),
            tag("TP3", lot.tier3Quantity ? Number(lot.tier3Price).toFixed(3) : "")
        ]
        return "<Item>" + parts.join("") + "</Item>"
    }

    function documentToBsx(doc) {
        let items = ""
        for (let i = 0; i < doc.lotCount; ++i)
            items += lotToItem(doc.lots.at(i))
        let currency = xmlEscape(doc.currencyCode || "RUB")
        return '<?xml version="1.0" encoding="UTF-8"?>'
            + "<BrickStoreXML>"
            + '<Inventory Currency="' + currency + '">'
            + items
            + "</Inventory></BrickStoreXML>"
    }

    function sendToBrickFox() {
        let doc = BrickStore.activeDocument
        if (!doc || !doc.lotCount) {
            throw new Error(qsTr("Откройте документ склада BrickStore."))
        }

        let pairing = ""
        if (typeof BrickStore.saveTextFileAs !== "function") {
            throw new Error(qsTr("Нужен BrickStore 1.1 или новее."))
        }

        pairingDialog.pendingXml = documentToBsx(doc)
        pairingDialog.pendingDoc = doc
        pairingDialog.visible = true
        pairingField.forceActiveFocus()
    }

    function postDocument(doc, xml, pairing) {
        let canceled = false
        let xhr = null
        doc.startBlockingOperation(qsTr("Отправка в BrickFox…"), function () {
            canceled = true
            if (xhr)
                xhr.abort()
        })
        xhr = new XMLHttpRequest()
        xhr.open("POST", ingestUrl)
        xhr.setRequestHeader("X-BrickFox-Pairing", pairing)
        xhr.setRequestHeader("Content-Type", "application/xml; charset=UTF-8")
        xhr.onreadystatechange = function () {
            if (xhr.readyState !== XMLHttpRequest.DONE)
                return
            if (canceled) {
                doc.endBlockingOperation()
                return
            }
            doc.endBlockingOperation()
            if (xhr.status !== 200) {
                console.log("BrickFox ingest HTTP " + xhr.status)
                return
            }
            let payload = {}
            try {
                payload = JSON.parse(xhr.responseText)
            } catch (exc) {
                console.log("BrickFox ingest: invalid JSON")
                return
            }
            if (!payload.preview_url) {
                console.log("BrickFox ingest: missing preview_url")
                return
            }
            Qt.openUrlExternally(payload.preview_url)
        }
        xhr.send(xml)
    }

    Window {
        id: pairingDialog
        title: qsTr("Код BrickFox")
        width: 460
        height: 210
        visible: false
        flags: Qt.Dialog
        transientParent: BrickStore.mainWindow
        property var pendingDoc: null
        property string pendingXml: ""

        Column {
            anchors.fill: parent
            anchors.margins: 16
            spacing: 10

            Text {
                width: parent.width
                wrapMode: Text.WordWrap
                text: qsTr("В кабинете BrickFox нажмите «Подготовить загрузку» и вставьте одноразовый код. Код действует 10 минут.")
            }
            TextInput {
                id: pairingField
                width: parent.width
                height: 28
                selectByMouse: true
            }
            Row {
                spacing: 8
                Rectangle {
                    width: 120
                    height: 32
                    color: "#2563eb"
                    Text {
                        anchors.centerIn: parent
                        color: "white"
                        text: qsTr("Отправить")
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            let pairing = pairingField.text.replace(/\s+/g, "")
                            if (!pairing.length)
                                return
                            pairingDialog.visible = false
                            postDocument(pairingDialog.pendingDoc, pairingDialog.pendingXml, pairing)
                            pairingField.text = ""
                        }
                    }
                }
                Rectangle {
                    width: 120
                    height: 32
                    color: "#e5e7eb"
                    Text {
                        anchors.centerIn: parent
                        text: qsTr("Отмена")
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: pairingDialog.visible = false
                    }
                }
            }
        }
    }
}
