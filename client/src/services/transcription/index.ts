import { LocalProvider } from './LocalProvider'
import type { TranscriptionProvider, WorkMode } from './types'

export type {
  TranscriptionProvider,
  TranscriptionCallbacks,
  StartOptions,
  StopOptions,
  FinalResult,
  ASRResult,
  WorkMode,
  ProviderState,
  AiExecutionSource,
  AiExecutionStatus,
} from './types'
export { MID_SESSION_DISCONNECT_ERROR } from './types'


const local = new LocalProvider()
export function getProvider(): TranscriptionProvider { return local }
export function getWorkMode(): WorkMode { return 'local' }
export async function switchProvider(mode:WorkMode):Promise<TranscriptionProvider> {
  if(mode !== 'local') throw Error('Offline build')
  return local
}
export async function initProviderFromStore():Promise<void> {}
