import {
  PublicClientApplication,
  InteractionRequiredAuthError
} from '@azure/msal-browser'

export const scopes = [
  'api://5e028ee6-894a-4c12-8a25-2e9de44a5ed2/access_as_user'
]

export const msal = new PublicClientApplication({
  auth: {
    clientId: 'f75ee699-e3cd-41c3-8bac-2985c6c84a10',
    authority: 'https://login.microsoftonline.com/common',
    redirectUri: window.location.origin,
    postLogoutRedirectUri: window.location.origin,
    navigateToLoginRequestUrl: false
  },
  cache: {
    cacheLocation: 'sessionStorage'
  }
})

export async function initializeAuth() {
  await msal.initialize()

  const result = await msal.handleRedirectPromise()

  const account =
    result?.account ||
    msal.getActiveAccount() ||
    msal.getAllAccounts()[0]

  if (account) {
    msal.setActiveAccount(account)
  }

  return account
}

export function login() {
  return msal.loginRedirect({
    scopes,
    prompt: 'select_account'
  })
}

export function logout() {
  return msal.logoutRedirect({
    account: msal.getActiveAccount()
  })
}

export async function getToken() {
  try {
    const result = await msal.acquireTokenSilent({
      scopes,
      account: msal.getActiveAccount()
    })

    return result.accessToken
  } catch (error) {
    if (error instanceof InteractionRequiredAuthError) {
      throw new Error('Please sign in again.')
    }

    throw error
  }
}
