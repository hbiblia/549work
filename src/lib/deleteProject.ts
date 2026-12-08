import { supabase } from './supabase';

export async function deleteProjectWithAttachments(projectId: string) {
	if (!supabase) throw new Error('Supabase is not configured.');

	const { data: attachments, error: attachmentsError } = await supabase
		.from('project_attachments')
		.select('storage_path')
		.eq('project_id', projectId);
	if (attachmentsError) throw attachmentsError;

	const paths = (attachments ?? []).map(({ storage_path }) => storage_path);
	if (paths.length) {
		const { error: storageError } = await supabase.storage
			.from('project-attachments')
			.remove(paths);
		if (storageError) throw storageError;
	}

	const { error } = await supabase.rpc('delete_my_project', { p_project_id: projectId });
	if (error) throw error;
}
