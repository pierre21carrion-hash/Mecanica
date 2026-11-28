const resetForm = $('#app form');
const resetMessage = $('#reset-message');

async function startRecovery() {
  if (!await ready) {
    resetMessage.textContent = 'Todavía falta conectar la aplicación a Supabase.';
    return;
  }
  // Register before awaiting Auth initialization so the recovery event is observed.
  let recoverySession = false;
  sb.auth.onAuthStateChange(event => {
    if (event !== 'PASSWORD_RECOVERY') return;
    recoverySession = true;
    history.replaceState(null, '', location.pathname);
    resetMessage.textContent = 'Elige una contraseña de al menos ocho caracteres.';
    resetForm.hidden = false;
  });
  await sb.auth.getSession();
  if (!recoverySession) resetMessage.textContent = 'Enlace vencido o inválido. Solicita otro desde el inicio de sesión.';

  resetForm.addEventListener('submit', async event => {
    event.preventDefault();
    if (!recoverySession) return;
    const button = resetForm.querySelector('button');
    button.disabled = true;
    try {
      const { error } = await sb.auth.updateUser({ password: new FormData(resetForm).get('password') });
      if (error) throw error;
      resetForm.hidden = true;
      resetMessage.textContent = 'Contraseña actualizada. Ya puedes volver a A Punto.';
    } catch {
      resetMessage.textContent = 'No pudimos actualizar la contraseña. Intenta con una nueva o solicita otro enlace.';
    } finally {
      button.disabled = false;
    }
  });
}

startRecovery().catch(() => { resetMessage.textContent = 'No pudimos verificar el enlace. Intenta de nuevo.'; });
