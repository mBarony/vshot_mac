import Foundation
import CoreGraphics
import Testing
@testable import VShotCore

@Suite("EditorState Tests")
struct EditorStateTests {
    private func makeTestImage(width: Int = 800, height: Int = 600) throws -> CGImage {
        let ctx = try #require(Renderer.makeContext(width: width, height: height))
        ctx.setFillColor(VColor.white.cgColor())
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return try #require(ctx.makeImage())
    }

    @Test func toolbarFitsInMinimumClientWidth() {
        #expect(EditorLayout.actionsEndX < EditorLayout.separator1X)
        #expect(EditorLayout.separator1X < EditorLayout.toolsStartX)
        #expect(EditorLayout.toolsEndX < EditorLayout.separator2X)
        #expect(EditorLayout.separator2X < EditorLayout.snapButtonRect.x)

        #expect(EditorLayout.hasRightBlocks(width: EditorConstants.minClientWidth))
        #expect(EditorLayout.statusMessageRect(width: EditorConstants.minClientWidth) != nil)

        for a in ToolbarAction.allCases {
            let ar = EditorLayout.actionRect(index: a.rawValue)
            #expect(EditorLayout.actionAt(ar.center) == a)
            #expect(EditorLayout.toolAt(ar.center) == nil)
        }
        for t in Tool.allCases {
            let tr = EditorLayout.toolRect(index: t.rawValue)
            #expect(EditorLayout.toolAt(tr.center) == t)
            #expect(EditorLayout.actionAt(tr.center) == nil)
        }
    }

    @Test func optionsPanelWidthAdaptsPerTool() {
        let rectW = EditorLayout.optionsWidth(for: .rectangle)
        let ovalW = EditorLayout.optionsWidth(for: .oval)
        let freeW = EditorLayout.optionsWidth(for: .freehand)
        let blurW = EditorLayout.optionsWidth(for: .blur)

        #expect(rectW > ovalW)
        #expect(ovalW > freeW)
        #expect(EditorLayout.swatchRect(for: .blur, canvasWidth: 1250) == nil)
        #expect(EditorLayout.swatchRect(for: .rectangle, canvasWidth: 1250) != nil)
        #expect(blurW > 200)

        let track = EditorLayout.sliderTrackRect(for: .rectangle, canvasWidth: 1250)
        for t in EditorConstants.minThickness...EditorConstants.maxThickness {
            let cx = EditorLayout.knobCenterX(thickness: t, track: track)
            #expect(EditorLayout.thicknessAt(x: cx, track: track) == t)
        }
    }

    @Test func cropIsNonDestructiveAndUndoable() throws {
        let img = try makeTestImage(width: 600, height: 400)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        #expect(editor.tool == .select)
        #expect(!editor.showsOptionsPanel)

        editor.chooseTool(.rectangle)
        #expect(editor.showsOptionsPanel)
        let p1 = editor.toClientPoint(VPoint(100, 100))
        let p2 = editor.toClientPoint(VPoint(200, 180))
        _ = editor.mouseDown(at: p1)
        editor.mouseMove(at: p2)
        editor.mouseUp(at: p2)

        #expect(editor.scene.shapes.count == 1)
        #expect(editor.selected == 0)

        editor.chooseTool(.select)
        let c1 = editor.toClientPoint(VPoint(50, 50))
        let c2 = editor.toClientPoint(VPoint(350, 250))
        _ = editor.mouseDown(at: c1)
        editor.mouseMove(at: c2)
        editor.mouseUp(at: c2)

        #expect(editor.scene.crop == VRect(x: 50, y: 50, width: 300, height: 200))
        #expect(editor.currentImage.width == 300)
        #expect(editor.currentImage.height == 200)
        #expect(editor.scene.shapes[0].area == VRect(x: 100, y: 100, width: 100, height: 80))

        #expect(editor.undo())
        #expect(editor.currentImage.width == 600)
        #expect(editor.currentImage.height == 400)

        #expect(editor.redo())
        #expect(editor.currentImage.width == 300)
    }

    @Test func resizeUndoAndPreservationAcrossEdits() throws {
        let img = try makeTestImage(width: 400, height: 200)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        editor.chooseResize(index: 4) // 2x
        #expect(editor.currentImage.width == 800)
        #expect(editor.currentImage.height == 400)
        #expect(editor.past.count == 1)

        editor.chooseResize(index: 4) // no-op
        #expect(editor.past.count == 1)

        editor.chooseTool(.rectangle)
        let p1 = editor.toClientPoint(VPoint(40, 20))
        let p2 = editor.toClientPoint(VPoint(140, 120))
        _ = editor.mouseDown(at: p1)
        editor.mouseMove(at: p2)
        editor.mouseUp(at: p2)
        #expect(editor.scene.shapes.count == 1)
        #expect(abs(editor.scene.shapes[0].area.x - 40) <= 1)
        #expect(abs(editor.scene.shapes[0].area.width - 100) <= 2)

        #expect(editor.undo())
        #expect(editor.scene.shapes.isEmpty)
        #expect(abs(editor.scene.factor - 2.0) < 0.0001)
        #expect(editor.currentImage.width == 800)

        #expect(editor.undo())
        #expect(abs(editor.scene.factor - 1.0) < 0.0001)
        #expect(editor.currentImage.width == 400)
    }

    @Test func zoomAnchorStabilityAndResizePreservation() throws {
        let img = try makeTestImage(width: 1280, height: 800)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 636)

        let anchor = VPoint(editor.view.x + 250, editor.view.y + 180)
        let beforeImgPt = editor.toImagePoint(anchor)

        for _ in 0..<5 {
            editor.mouseWheel(deltaSteps: 1, ctrl: false, shift: false, at: anchor)
        }
        let afterImgPt = editor.toImagePoint(anchor)
        #expect(abs(afterImgPt.x - beforeImgPt.x) <= 2)
        #expect(abs(afterImgPt.y - beforeImgPt.y) <= 2)

        editor.zoomActual()
        #expect(abs(editor.scale - 1.0) < 0.001)

        editor.resizeCanvas(width: 1400, height: 740)
        #expect(abs(editor.scale - 1.0) < 0.001)

        editor.zoomFit()
        #expect(abs(editor.zoom - 1.0) < 0.001)
        #expect(editor.panX == 0)
        #expect(editor.panY == 0)
    }

    @Test func textTypingUnicodeBackspaceAndCancelRestore() throws {
        let img = try makeTestImage(width: 600, height: 400)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        editor.chooseTool(.text)
        #expect(editor.style.filled)

        let clickPt = editor.toClientPoint(VPoint(100, 100))
        _ = editor.mouseDown(at: clickPt)
        editor.mouseUp(at: clickPt)
        #expect(editor.typing)

        editor.insertTypedString("Olá\nSão")
        editor.backspaceTyped()
        editor.backspaceTyped()
        #expect(editor.typed == "Olá\nS")

        editor.finishText()
        #expect(!editor.typing)
        #expect(editor.scene.shapes.count == 1)
        #expect(editor.scene.shapes[0].text == "Olá\nS")

        editor.chooseTool(.select)
        let mid = editor.toClientPoint(editor.scene.shapes[0].area.center)
        _ = editor.doubleClick(at: mid)
        #expect(editor.typing)
        editor.insertTypedString(" modificado")
        _ = editor.handleEscape()
        #expect(!editor.typing)
        #expect(editor.scene.shapes.count == 1)
        #expect(editor.scene.shapes[0].text == "Olá\nS")
    }

    @Test func escapePrecedenceAndClickToSelectWithDrawingTool() throws {
        let img = try makeTestImage(width: 600, height: 400)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        editor.chooseTool(.rectangle)
        let p1 = editor.toClientPoint(VPoint(100, 100))
        let p2 = editor.toClientPoint(VPoint(250, 220))
        _ = editor.mouseDown(at: p1)
        editor.mouseMove(at: p2)
        editor.mouseUp(at: p2)
        #expect(editor.selected == 0)

        editor.paletteOpen = true
        #expect(editor.handleEscape() == .none)
        #expect(!editor.paletteOpen)
        #expect(editor.selected == 0)

        #expect(editor.handleEscape() == .none)
        #expect(editor.selected == -1)

        editor.chooseTool(.oval)
        let inside = editor.toClientPoint(VPoint(150, 150))
        _ = editor.mouseDown(at: inside)
        editor.mouseUp(at: inside)
        #expect(editor.selected == 0)
        #expect(editor.scene.shapes.count == 1)

        #expect(editor.handleEscape() == .none)
        #expect(editor.handleEscape() == .requestClose)
    }

    @Test func toolFamilySwitchingAndBackdropSingleInstance() throws {
        let img = try makeTestImage(width: 400, height: 300)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        editor.chooseTool(.highlighter)
        #expect(editor.color == .yellow)
        #expect(editor.thickness == 12)

        editor.chooseTool(.rectangle)
        #expect(editor.color == .red)
        #expect(editor.thickness == 3)

        editor.chooseTool(.backdrop)
        #expect(editor.scene.shapes.count == 1)
        #expect(editor.selected == 0)
        editor.chooseTool(.select)
        editor.chooseTool(.backdrop)
        #expect(editor.scene.shapes.count == 1)
        #expect(editor.selected == 0)
    }

    @Test func styleChangePreservesOtherFields() throws {
        let img = try makeTestImage(width: 400, height: 300)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)

        editor.chooseTool(.rectangle)
        let p1 = editor.toClientPoint(VPoint(50, 50))
        let p2 = editor.toClientPoint(VPoint(150, 150))
        _ = editor.mouseDown(at: p1)
        editor.mouseMove(at: p2)
        editor.mouseUp(at: p2)

        editor.chooseStyle(slot: 0)
        editor.chooseStyle(slot: 3)
        editor.setThickness(8)
        let s = editor.scene.shapes[0]
        #expect(s.thickness == 8)
        #expect(s.style.rounded)
        #expect(s.style.filled)
        #expect(!s.style.opaque)
    }

    @Test func fullChromeRenderDoesNotCrash() throws {
        let img = try makeTestImage(width: 800, height: 500)
        let editor = EditorState(source: img, canvasWidth: 1250, canvasHeight: 600)
        editor.chooseTool(.rectangle)
        editor.paletteOpen = true

        let ctx = try #require(Renderer.makeContext(width: 1250, height: 644))
        EditorChromeRenderer.drawCanvasAndImage(state: editor, in: ctx)
        EditorChromeRenderer.drawToolbar(state: editor, in: ctx)
        EditorChromeRenderer.drawOverlays(state: editor, in: ctx)
        EditorChromeRenderer.drawPanels(state: editor, in: ctx)
        EditorChromeRenderer.drawPickerBlock(state: editor, in: ctx)
        #expect(ctx.makeImage() != nil)
    }
}
