//
//  PolishTests.swift
//  WingDeckTests
//

import Testing
@testable import WingDeck

struct DeckPageNavigationTests {
    @Test func nachbarnOhneUmlauf() {
        #expect(DeckPage.system.moved(by: 1) == .actions)
        #expect(DeckPage.system.moved(by: -1) == .system)
        #expect(DeckPage.allCases.last?.moved(by: 1) == DeckPage.allCases.last)
    }

    @Test func seiteAusNummer() {
        #expect(DeckPage(number: 1) == .system)
        #expect(DeckPage(number: DeckPage.allCases.count) == DeckPage.allCases.last)
        #expect(DeckPage(number: 0) == nil)
        #expect(DeckPage(number: 99) == nil)
    }
}

struct PagerMathTests {
    @Test func zielNachStreckeOderSchwung() {
        // Breite 400: ab 100 pt Strecke oder 200 pt Schwung weiter.
        #expect(PagerMath.target(index: 1, count: 4, translation: -120, predicted: -130, width: 400) == 2)
        #expect(PagerMath.target(index: 1, count: 4, translation: -40, predicted: -260, width: 400) == 2)  // Schnippen
        #expect(PagerMath.target(index: 1, count: 4, translation: -40, predicted: -60, width: 400) == 1)   // zurückfedern
        #expect(PagerMath.target(index: 1, count: 4, translation: 150, predicted: 300, width: 400) == 0)
        #expect(PagerMath.target(index: 3, count: 4, translation: -300, predicted: -600, width: 400) == 3) // letzte Seite
    }

    @Test func gummibandAnDenRaendern() {
        #expect(PagerMath.dragOffset(100, index: 0, count: 4) == 30)
        #expect(PagerMath.dragOffset(-100, index: 3, count: 4) == -30)
        #expect(PagerMath.dragOffset(-100, index: 0, count: 4) == -100)
    }

    @Test func richtungWirdErstNachEinigenPunktenEntschieden() {
        #expect(PagerMath.isHorizontal(dx: 3, dy: 2) == nil)
        #expect(PagerMath.isHorizontal(dx: -20, dy: 5) == true)
        #expect(PagerMath.isHorizontal(dx: 18, dy: 20) == true)    // leicht schräg zählt noch
        #expect(PagerMath.isHorizontal(dx: 5, dy: -30) == false)   // Liste scrollen
    }
}
