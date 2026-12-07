<script lang="ts" setup>
import { provide, onBeforeMount, onBeforeUnmount, onMounted } from 'vue';
import BaseLayout from './BaseLayout.vue';
import DemoFooter from '@/features/execution/logs/components/DemoFooter.vue';
import { WorkflowStateKey, WorkflowDocumentStoreKey } from '@/app/constants/injectionKeys';
import { useProvideWorkflowId } from '@/app/composables/useProvideWorkflowId';
import { useWorkflowState } from '@/app/composables/useWorkflowState';
import { useWorkflowInitialization } from '@/app/composables/useWorkflowInitialization';
import { usePostMessageHandler } from '@/app/composables/usePostMessageHandler';

const workflowState = useWorkflowState();
provide(WorkflowStateKey, workflowState);

const {
	initializeData,
	currentWorkflowDocumentStore,
	cleanup: cleanupInitialization,
} = useWorkflowInitialization(workflowState);

useProvideWorkflowId();
provide(WorkflowDocumentStoreKey, currentWorkflowDocumentStore);

const { setup: setupPostMessages, cleanup: cleanupPostMessages } = usePostMessageHandler({
	workflowState,
	currentWorkflowDocumentStore,
});

onBeforeMount(() => {
	setupPostMessages();
});

onMounted(async () => {
	// When embedded as an Academy canvas preview (?source=academy), the parent
	// portal sends workflows via postMessage — no n8n backend session exists.
	// Skip authenticated API calls (credentials, workflows) to avoid 401 errors.
	// Node types are already loaded in usePostMessageHandler.setup() before
	// n8nReady is emitted, so icons are guaranteed to be present on first render.
	const params = new URLSearchParams(window.location.search);
	if (params.get('source') === 'academy') return;
	await initializeData();
});

onBeforeUnmount(() => {
	cleanupPostMessages();
	cleanupInitialization();
});
</script>

<template>
	<BaseLayout>
		<RouterView />
		<template #footer>
			<DemoFooter />
		</template>
	</BaseLayout>
</template>
