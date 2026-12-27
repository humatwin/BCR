package ca.bcr.app

import java.util.concurrent.atomic.AtomicLong
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.rules.ExternalResource

/** Fil principal en temps virtuel, faux serveur sur ses propres fils et horloge déplaçable. */
@OptIn(ExperimentalCoroutinesApi::class)
internal class Loop(val market: FakeMarket? = null) : ExternalResource() {
    val clock = TestCoroutineScheduler()
    val server = FakeBcr()
    val time = AtomicLong(1_800_000_000_000)
    val secrets = MemoryStore()
    val phone = FakePhone()
    private val work = SupervisorJob()
    val rig = Rig(server, CoroutineScope(work + Dispatchers.Default), secrets, now = time::get, device = phone, widgets = phone, market = market)
    val services get() = rig.services

    override fun before() = Dispatchers.setMain(StandardTestDispatcher(clock))
    /** Plus rien ne doit revenir sur le fil principal au moment où il est rendu. */
    override fun after() {
        runBlocking { work.cancelAndJoin() }
        Dispatchers.resetMain()
    }

    fun advance(milliseconds: Long) = clock.advanceTimeBy(milliseconds)

    fun until(condition: () -> Boolean) {
        val limit = System.nanoTime() + 5_000_000_000
        do {
            clock.runCurrent()
            if (condition()) return
            Thread.sleep(2)
        } while (System.nanoTime() < limit)
        error("État attendu jamais atteint. Appels : ${server.names()}")
    }

    /** Laisse à un appel indésirable le temps de partir avant de vérifier qu’il n’existe pas. */
    fun settle() = repeat(20) { clock.runCurrent(); Thread.sleep(5) }
}

internal const val Conflict = """{"ok":false,"code":"conflict","message":{"fr":"Le classement a changé.","en":"The ranking changed."}}"""
