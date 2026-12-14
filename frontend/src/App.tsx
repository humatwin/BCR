import { previewResources } from './app/mock-data'
import { Panel } from './shared/ui/Panel'
import { StatusBadge } from './shared/ui/StatusBadge'
import './App.css'

function App() {
  return (
    <div className="app-frame">
      <header className="topbar">
        <a className="brand" href="/" aria-label="BCR home">
          <span className="brand-mark" aria-hidden="true">B</span>
          <span>BCR</span>
        </a>
        <StatusBadge>Mock data</StatusBadge>
      </header>

      <main className="main-content">
        <section className="intro" aria-labelledby="page-title">
          <p className="eyebrow">Badminton Canada Rankings</p>
          <h1 id="page-title">Frontend foundation</h1>
          <p className="intro-copy">
            A responsive application shell with a typed boundary to the existing BCR API.
            Product screens and visual direction will be shaped next.
          </p>
        </section>

        <section className="resource-grid" aria-label="API-ready areas">
          {previewResources.map((resource) => (
            <Panel key={resource.id} className="resource-card">
              <div className="resource-topline">
                <span className="resource-dot" aria-hidden="true" />
                <span className="resource-contract">{resource.contract}</span>
              </div>
              <h2>{resource.title}</h2>
              <p>{resource.description}</p>
            </Panel>
          ))}
        </section>

        <p className="data-note">
          Preview only. No live rankings, player records, or tournament status are shown.
        </p>
      </main>

      <footer className="footer">
        <span>BCR</span>
        <span>Local development preview</span>
      </footer>
    </div>
  )
}

export default App
