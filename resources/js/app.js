import './bootstrap';
import 'bootstrap';
import Quill from 'quill';
import 'quill/dist/quill.snow.css';
import './script';

document.querySelectorAll('[data-quill-editor]').forEach((container) => {
    const form = container.closest('form');
    const input = form.querySelector(container.dataset.input);
    const quill = new Quill(container, {
        theme: 'snow',
        modules: {
            toolbar: [
                [{ font: [] }, { size: ['small', false, 'large', 'huge'] }],
                [{ header: [1, 2, 3, false] }],
                ['bold', 'italic', 'underline', 'strike', { script: 'sub' }, { script: 'super' }],
                [{ color: [] }, { background: [] }],
                [{ list: 'ordered' }, { list: 'bullet' }, { indent: '-1' }, { indent: '+1' }],
                [{ align: [] }],
                ['link', 'image', 'video'],
                ['blockquote', 'code-block', 'clean']
            ]
        }
    });

    if (input.value) {
        quill.clipboard.dangerouslyPasteHTML(input.value);
    }

    form.addEventListener('submit', () => {
        input.value = quill.root.innerHTML;
    });
});
