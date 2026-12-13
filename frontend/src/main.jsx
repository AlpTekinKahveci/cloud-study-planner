import React, { useEffect, useState, useRef } from 'react'
import { createRoot } from 'react-dom/client'
import { initializeAuth, login, logout } from './auth'
import { api, trackEvent } from './api'
import { setAnalyticsEnabled } from './analytics'
import './style.css'

function App() {
  const [account, setAccount] = useState(null)
  const [analyticsEnabled, setAnalytics] = useState(false)
  const [initializing, setInitializing] = useState(true)
  const [verified, setVerified] = useState(false)
  const [tasks, setTasks] = useState([])
  const [notes, setNotes] = useState([])
  const [title, setTitle] = useState('')
  const [course, setCourse] = useState('')
  const [file, setFile] = useState(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const [message, setMessage] = useState('')

  const fileInput = useRef(null)

  const completed = tasks.filter(t => t.completed).length
  const progress = tasks.length
    ? Math.round(completed / tasks.length * 100)
    : 0

  useEffect(() => {
    initializeAuth()
      .then(user => setAccount(user || null))
      .catch(err => setError(err.message))
      .finally(() => setInitializing(false))
  }, [])

  useEffect(() => {
    if (account) {
      refresh().catch(err => setError(err.message))
    }
  }, [account])

  const hasPending = notes.some(n => n.status === 'PENDING')

  useEffect(() => {
    if (!account || !hasPending) return

    const timer = setInterval(async () => {
      try {
        const result = await api('/notes')
        setNotes(result.notes)
      } catch (err) {
        setError(err.message)
      }
    }, 4000)

    return () => clearInterval(timer)
  }, [account, hasPending])

  async function refresh() {
    await api('/me')
    setVerified(true)

    const [taskData, noteData] = await Promise.all([
      api('/tasks'),
      api('/notes')
    ])

    setTasks(taskData.tasks)
    setNotes(noteData.notes)
  }

  async function run(action) {
    setBusy(true)
    setError('')
    setMessage('')

    try {
      await action()
    } catch (err) {
      setError(err.message)
    } finally {
      setBusy(false)
    }
  }

  function createTask(event) {
    event.preventDefault()

    run(async () => {
      await api('/tasks', 'POST', { title, course })

      trackEvent('study_task_created')

      setTitle('')
      setCourse('')
      setMessage('Study task created successfully.')
      await refresh()
    })
  }

  function toggleTask(task) {
    run(async () => {
      await api(`/tasks/${task.task_id}`, 'PATCH', {
        completed: !task.completed
      })

      if (!task.completed) {
        trackEvent('study_task_completed')
      }

      await refresh()
    })
  }

  function deleteTask(task) {
    run(async () => {
      await api(`/tasks/${task.task_id}`, 'DELETE')
      await refresh()
      setMessage('Task deleted.')
    })
  }

  function uploadNote(event) {
    event.preventDefault()

    if (!file) return

    if (file.size > 2 * 1024 * 1024) {
      setError('Maximum file size is 2 MB.')
      return
    }

    run(async () => {
      const content = await new Promise((resolve, reject) => {
        const reader = new FileReader()

        reader.onload = () => {
          resolve(String(reader.result).split(',')[1])
        }

        reader.onerror = () => {
          reject(new Error('Could not read file.'))
        }

        reader.readAsDataURL(file)
      })

      await api('/notes/upload', 'POST', {
        filename: file.name,
        content
      })

      trackEvent('upload_note', {
        file_type: file.name.toLowerCase().endsWith('.pdf')
          ? 'pdf'
          : 'txt'
      })

      setFile(null)
      if (fileInput.current) fileInput.current.value = ''

      setMessage('File uploaded. Lambda is processing your note.')
      await refresh()
    })
  }

  function deleteNote(note) {
    if (!window.confirm('Permanently delete this note?')) return

    run(async () => {
      await api(`/notes/${note.note_id}`, 'DELETE')
      await refresh()
      setMessage('Note deleted successfully.')
    })
  }

  function downloadNote(note) {
    run(async () => {
      const result = await api(
        `/notes/${note.note_id}/download`
      )

      window.location.assign(result.url)
    })
  }

  if (initializing) {
    return (
      <div className="center-screen">
        <div className="spinner"></div>
        <p>Initializing Cloud Study Planner...</p>
      </div>
    )
  }

  if (!account) {
    return (
      <div className="login-screen">
        <div className="login-card">
          <div className="brand-icon">C</div>
          <div className="eyebrow">MULTI-CLOUD APPLICATION</div>

          <h1>Cloud Study Planner</h1>

          <p>
            Organize your study tasks, track your progress
            and securely store your course notes.
          </p>

          <button
            className="microsoft-button"
            disabled={busy}
            onClick={() => run(login)}
          >
            <span className="ms-logo">
              <i></i><i></i><i></i><i></i>
            </span>
            Sign in with Microsoft
          </button>

          {error && <div className="alert error">{error}</div>}

          <div className="cloud-tags">
            <span>Google Cloud</span>
            <span>AWS</span>
            <span>Microsoft Entra ID</span>
          </div>

          <small>Secure authentication · Serverless architecture</small>
        </div>
      </div>
    )
  }

  return (
    <div className="app">
      <aside className="sidebar">
        <div className="brand">
          <div className="brand-icon">C</div>
          <div>
            <strong>Cloud Study</strong>
            <small>PLANNER</small>
          </div>
        </div>

        <div className="nav-label">WORKSPACE</div>
        <nav>
          <a href="#dashboard">Overview</a>
          <a href="#tasks">Study Tasks</a>
          <a href="#notes">Course Notes</a>
        </nav>

        <div className="sidebar-bottom">
          <div className="nav-label">INFRASTRUCTURE</div>
          <div className="service">Google Cloud · Frontend</div>
          <div className="service">AWS · Backend</div>
          <div className="service">Entra ID · Authentication</div>
        </div>
      </aside>

      <main className="main">
        <header className="topbar">
          <div>
            <div className="eyebrow">YOUR STUDY WORKSPACE</div>
            <h1>Dashboard</h1>
          </div>

          <div className="profile">
            <span>{account.name || account.username}</span>
            <button
              className="secondary"
              onClick={() => run(logout)}
              disabled={busy}
            >
              Sign out
            </button>
          </div>
        </header>

        <section className="hero" id="dashboard">
          <div>
            <div className="eyebrow">STUDY SMARTER</div>
            <h2>Welcome back!</h2>
            <p>One workspace for all your study goals.</p>
          </div>

          <div className="connection">
            <span className={verified ? 'dot online' : 'dot'} />
            {verified ? 'Secure API connection' : 'Connecting to API'}
          </div>
        </section>

        {error && (
          <div className="alert error" role="alert">{error}</div>
        )}

        {message && (
          <div className="alert success" role="status">{message}</div>
        )}

        <section className="stats">
          <div className="stat">
            <span>Total tasks</span>
            <strong>{tasks.length}</strong>
          </div>

          <div className="stat">
            <span>Completed</span>
            <strong>{completed}</strong>
          </div>

          <div className="stat">
            <span>Study progress</span>
            <strong>{progress}%</strong>
            <div className="progress">
              <div style={{ width: `${progress}%` }} />
            </div>
          </div>

          <div className="stat">
            <span>Course notes</span>
            <strong>{notes.length}</strong>
          </div>
        </section>

        <section className="panel" id="tasks">
          <div className="panel-heading">
            <div>
              <h2>Study Tasks</h2>
              <p>Create and manage your learning goals.</p>
            </div>
            <button
              className="secondary"
              onClick={() => run(refresh)}
              disabled={busy}
            >
              Refresh
            </button>
          </div>

          <form className="task-form" onSubmit={createTask}>
            <input
              placeholder="Course name"
              value={course}
              onChange={e => setCourse(e.target.value)}
              maxLength={100}
              required
            />
            <input
              placeholder="What do you need to study?"
              value={title}
              onChange={e => setTitle(e.target.value)}
              maxLength={200}
              required
            />
            <button disabled={busy || !verified}>
              + Add task
            </button>
          </form>

          <div className="items">
            {!tasks.length && (
              <div className="empty">No study tasks yet.</div>
            )}

            {tasks.map(task => (
              <div className="item" key={task.task_id}>
                <input
                  type="checkbox"
                  checked={task.completed}
                  onChange={() => toggleTask(task)}
                  disabled={busy}
                  aria-label="Toggle task completion"
                />

                <div className="item-info">
                  <strong className={task.completed ? 'done' : ''}>
                    {task.title}
                  </strong>
                  <small>{task.course || 'General'}</small>
                </div>

                <span className={`status ${task.completed ? 'processed' : 'pending'}`}>
                  {task.completed ? 'COMPLETED' : 'TO DO'}
                </span>

                <button
                  className="danger"
                  disabled={busy}
                  onClick={() => deleteTask(task)}
                >
                  Delete
                </button>
              </div>
            ))}
          </div>
        </section>

        <section className="panel" id="notes">
          <div className="panel-heading">
            <div>
              <h2>Course Notes</h2>
              <p>Private cloud storage with automatic processing.</p>
            </div>
          </div>

          <form className="upload-form" onSubmit={uploadNote}>
            <div>
              <strong>Upload a study document</strong>
              <p>PDF or TXT · Maximum 2 MB</p>

              <input
                ref={fileInput}
                type="file"
                accept=".pdf,.txt"
                onChange={e => setFile(e.target.files[0] || null)}
              />
            </div>

            <button disabled={busy || !file || !verified}>
              Upload file
            </button>
          </form>

          <div className="items">
            {!notes.length && (
              <div className="empty">No course notes uploaded yet.</div>
            )}

            {notes.map(note => (
              <div className="item" key={note.note_id}>
                <div className="file-icon">DOC</div>

                <div className="item-info">
                  <strong>{note.filename}</strong>
                  <small>
                    {(note.file_size / 1024).toFixed(1)} KB
                  </small>
                </div>

                <span className={`status ${note.status.toLowerCase()}`}>
                  {note.status}
                </span>

                <button
                  className="secondary"
                  disabled={busy || note.status !== 'PROCESSED'}
                  onClick={() => downloadNote(note)}
                >
                  Download
                </button>

                <button
                  className="danger"
                  disabled={busy || note.status === 'PENDING'}
                  onClick={() => deleteNote(note)}
                >
                  Delete
                </button>
              </div>
            ))}
          </div>

          <div className="flow">
            S3 Upload → Lambda Event → DynamoDB
          </div>
        </section>

        <div className="analytics-settings">
          <small>
            Optional analytics: share anonymous interaction
            events with Google Analytics.
          </small>
          <button
            className="secondary"
            onClick={() => {
              setAnalyticsEnabled(!analyticsEnabled)
              setAnalytics(!analyticsEnabled)
            }}
          >
            {analyticsEnabled
              ? 'Disable analytics'
              : 'Enable analytics'}
          </button>
        </div>

        <footer>
          Cloud Study Planner · Multi-cloud Term Project · 2026
        </footer>
      </main>
    </div>
  )
}

createRoot(document.getElementById('root')).render(<App />)
