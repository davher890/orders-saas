import { html } from 'hono/html'

const PAGES = {
  confirm: {
    title: '¿Dejar de recibir correos?',
    text: 'Pulsa el botón y no volveremos a escribirte a esta dirección.',
  },
  done: {
    title: 'No recibirás más correos',
    text: 'Hemos apuntado tu baja. Ya puedes cerrar esta página.',
  },
  notFound: {
    title: 'Este enlace no funciona',
    text: 'Puede que se haya copiado incompleto. Ábrelo otra vez desde el correo, o responde a ese correo y te damos de baja.',
  },
  tryAgain: {
    title: 'No hemos podido apuntar tu baja',
    text: 'Espera un minuto y vuelve a abrir el enlace del correo.',
  },
}

/** Has no scripts and loads nothing. The form is sent to the address of the page itself. */
export function renderPage(name: keyof typeof PAGES) {
  const { title, text } = PAGES[name]
  return html`<!DOCTYPE html>
<html lang="es">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>${title}</title>
<style>
  * { box-sizing: border-box; }
  body { margin: 0; min-height: 100vh; display: grid; place-items: center; padding: 24px;
    background: #FBF4E9; color: #2A1A14; font: 1.125rem/1.55 system-ui, sans-serif; }
  main { width: 100%; max-width: 30rem; }
  h1 { margin: 0 0 12px; color: #8C2F1B; font: 800 2rem/1.1 Georgia, serif; }
  p { margin: 0; }
  button { width: 100%; min-height: 56px; margin-top: 28px; padding: 12px 24px; border: 0;
    border-radius: 6px; background: #8C2F1B; color: #FBF4E9; font: inherit; font-weight: 700;
    cursor: pointer; }
  button:hover { background: #6E2212; }
  button:focus-visible { outline: 3px solid #2A1A14; outline-offset: 3px; }
</style>
</head>
<body>
<main>
<h1>${title}</h1>
<p>${text}</p>
${name === 'confirm' ? html`<form method="post"><button>Dejar de recibir correos</button></form>` : ''}
</main>
</body>
</html>`
}
